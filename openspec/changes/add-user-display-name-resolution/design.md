# Design

## Context

`Resolve-ImportUserValue` (`src/Converters/UserResolver.ps1`) handles each
person value:

1. A value that matches no identifier pattern is an allowed site group name
   or `user-identifier-invalid`.
2. Identifiers are looked up in a site-user index (`Get-PnPUser`, built once
   per run, keyed by e-mail, login name and account).
3. Misses go to the people picker (`clientPeoplePickerResolveUser`,
   `PrincipalSource` 15, `PrincipalType` 1 or 5), and only exact matches of
   the key or e-mail count.
4. A directory-only user becomes a `PendingUser` with the warning
   `user-will-be-added`, and is added to the site only during a real import.

Results are cached per field and value for the run (`Invoke-ImportResolution`).
Multi-value fields are split at `multiValueDelimiter` (default `;`), which
matches how a SharePoint export joins several people.

## Goals / Non-Goals

**Goals:**

- Resolve exact, unambiguous display names when the user opts in.
- Treat any doubt as an error, never as a guess.
- Keep the decision traceable in the report without exposing names.

**Non-Goals:**

- Fuzzy matching, name reordering, interactive choice.
- Changing how identifiers (e-mail, UPN, claims) are resolved.

## Decisions

### D1: Option in `options`, switch on the command line

`options.resolveUserDisplayNames` (boolean, default `false`) goes into the
profile schema, `$script:OptionPaths` (`ResolveUserDisplayNames`) and the
defaults. `-ResolveUserDisplayNames` is a `[switch]` on `Import-SPListData`.
The existing option merge already lets a bound switch, including
`:$false`, override the profile. The resolver reads the option from its
settings, like `MultiValueDelimiter`.

### D2: Order of interpretation

For a value that matches no identifier pattern:

1. an allowed site group name, as today (a group named like a person keeps
   winning, as documented);
2. only with the option: a display name (D3);
3. otherwise: `user-identifier-invalid`, as today.

Values that look like identifiers never go through display-name matching.

### D3: Display-name matching in both sources

- **Site users:** a second index, `SiteUsersByTitle`, built in the same
  `Get-PnPUser` pass from `Title` (case-insensitive, trimmed). It holds only
  principals with a login name of a person (`i:0#.f|membership|...`), not
  groups or system accounts.
- **Directory:** the people picker with the display name as `QueryString`,
  `PrincipalType` 1 (users only, even if the field allows groups, because
  groups are handled in D2.1). A candidate counts only if its `DisplayText`
  equals the value (case-insensitive, trimmed). The resolved entity
  (`IsResolved`) is checked the same way, because the picker also resolves
  prefixes.
- **Union:** the distinct login names from both sources, compared by
  account (`Get-ImportLoginAccount`):
  - 0 → `user-not-found`;
  - more than 1 → `user-ambiguous`;
  - 1 → that person. If the person is a site user, the result is its ID;
    otherwise it is a `PendingUser` with `user-will-be-added`.

The directory is asked **even when the site has a unique match**, because a
second person with the same name in the directory makes the name ambiguous.
That costs one picker call per distinct name. The cache keeps it at one
call per run. In the user's case that is a few hundred calls, which is
acceptable for a dry run. A site user who no longer exists in the directory
(left the company) still resolves from the site alone.

Alternative considered: ask the directory only when the site has no match.
Rejected, because a site that holds one of two namesakes would silently get
the wrong person.

### D4: Selection group and multi-value

After resolution, the person goes through the existing selection-group
check (`user-not-in-selection-group`) and, for UserMulti, the per-item
handling. Nothing new is needed there.

### D5: Report note from a run counter

A resolution made by display name carries a marker
(`MatchedBy = 'DisplayName'`). The cache stores it with the result, so every
item served from the cache keeps it. Resolution is cached per distinct
value, so the resolver alone cannot count uses. The conversion stage
therefore counts **items** whose resolution has the marker, and collects
their distinct keys (field and value) in a set held in the run context.
Only the two counts leave the stage. The report model gets `displayNameMatches { values, distinctNames }`, and
the notes builder adds: "N person value(s) were matched by display name (M
distinct name(s)); check them before a real import." No names appear in
the note or in the model.

### D6: Messages

Existing messages stay unchanged and contain no value. When the option is
off, the `user-identifier-invalid` message gains a hint: "Display names are
not accepted (see the option resolveUserDisplayNames)." The hint helps the
user and names no value.

## Risks / Trade-offs

- [The wrong person with the same name, where only one of them is visible
  to the picker (for example a guest)] → Accepted residual risk of an
  opt-in feature. It is mitigated by the report note and by the dry run,
  which shows `user-will-be-added` for directory-only matches.
- [Picker throttling with many distinct names] → One call per distinct name
  per run, sequential, as for e-mail misses today. Throttling surfaces as a
  run error from PnP.
- [Names in "Last, First" form contain a comma] → No conflict with the
  default delimiter `;`. The docs warn not to set `multiValueDelimiter` to
  `,` with this option.
- [The picker's `DisplayText` format differs from the stored user `Title`]
  → To be confirmed by the integration test (task 4.1) on the test tenant.
  If they differ, match on `EntityData.Title` as well.
