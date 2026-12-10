# Design

## Context

Resolvers share the contract and registry of `add-value-converters` (D1 there:
`-Value -Field -Context` → `Value` + `Issues`). Unlike converters, they need a
PnP connection (`sharepoint-connection`) and field schema details from
`schema-discovery`. They run during validation, before any write
(`record-validation`). The motivation is in proposal.md.

PnP.PowerShell 3.5.0 is pinned. Unit tests mock every PnP cmdlet. One
integration test per resolver runs against the dedicated test site.

## Goals / Non-Goals

**Goals:**

- Correct identifiers or a precise error for every value, before any write.
- Few round trips: imports of thousands of rows with a handful of distinct
  people, lookup and term values must not issue thousands of queries.
- Read-only, except the documented user ensure during a real import.

**Non-Goals:**

- Fuzzy or display-name matching. That could be a later `mapping-assistance`
  style suggestion feature, never an automatic resolution.
- Writing the resolved values (`import-execution`).

## Decisions

### D1: Two-phase resolution with a per-run cache

The engine first collects the **distinct** values per resolver field over all
records (after multi-value splitting), resolves them in bulk, and then maps
the results back to records. `ResolverCache` is keyed by
`(field internal name, normalized value)` and stores hits and misses. It
lives for one `Import-SPListData` run and is never persisted, because user,
lookup and term data can change between runs. Rejected: resolving per
record. It is simpler, but O(records) round trips and slow throttled imports.

### D2: Users: site first, then the people picker; ensure only on execute

1. `Get-PnPUser` (site user information list), loaded once and matched on
   `Email`, `UserPrincipalName`, and `LoginName`.
2. Misses: SharePoint's people picker
   (`/_api/SP.UI.ApplicationPages.ClientPeoplePickerWebServiceInterface.clientPeoplePickerResolveUser`
   via `Invoke-PnPSPRestMethod`). This is the read-only API the SharePoint UI
   uses, so it respects the tenant's sharing and guest settings and the
   field's people/groups mode.
3. Picker hits that are not site users → valid plus `user-will-be-added`.
   With `-Execute`, after confirmation and before the first batch,
   `New-PnPUser -LoginName` ensures them, and their IDs are filled in.
   Ensure happens per distinct user once.

Rejected: calling `EnsureUser` during validation. It is a write and would
happen in dry runs. Also rejected: Microsoft Graph user lookup, which needs
additional Graph permissions on the app registration and does not answer
"can this user be picked in this site".

Selection-group check: `Get-PnPGroupMember -Group <SelectionGroup>`, once per
field (cached). Nested Entra ID groups inside the SharePoint group are not
expanded. See Risks.

Value format for writing: user IDs (`[int]`, or a list of ints for UserMulti),
which `Add-PnPListItem -Values` accepts.

### D3: Lookups: prefetch small lists, query large ones

The lookup list (`LookupList` GUID, in `LookupWebId`) and the key field are
determined once. If the lookup list has ≤ 5,000 items (the list view
threshold), all items are loaded once with only `ID` and the key field
(`Get-PnPListItem -Fields ... -PageSize 2000`) and indexed in memory. Larger
lists are queried in CAML `<In>` batches of up to 500 distinct values on the
key field, which should be indexed (otherwise SharePoint throttles; this is
reported as a warning when the key field is not indexed). Matching rules
follow the spec (case-insensitive text, numeric IDs). Value format: lookup
item ID(s).

Rejected: one CAML query per value. It is simple, but slow and throttled
(see D1).

### D4: Taxonomy: load the term set once per field

`Get-PnPTermSet` / `Get-PnPTerm -Recursive -IncludeChildTerms` for the
field's `TermSetId` (via its `SspId`), with labels in all working languages,
`IsDeprecated` and `IsAvailableForTagging`. The anchor subtree is filtered
in memory. An index maps label → list of terms (with paths) and GUID →
term. Path values are split at `>`, which is a character SharePoint
forbids in term labels, so the path syntax never collides with a label.
Value format: term GUID strings, which PnP turns into the hidden-field
taxonomy values.

Rejected: path separator `;` or `|`. `;` is the default
`multiValueDelimiter`, and `|` is used in SharePoint's internal
`Label|GUID` notation.

### D5: Issue messages without identifiers

The resolver puts user identifiers only in `Issue.Value` (the shared issue
shape). Lookup keys and term labels are business data, not personal data,
and may appear in messages. Reporting decides where `Value` is shown.

## Risks / Trade-offs

- [The people picker resolves users that later fail at write time (e.g.
  blocked accounts)] → the write fails for that record only, and
  `import-execution` reports it as `Failed`.
- [Selection groups that contain Entra ID security groups: membership via
  nested groups is not visible through `Get-PnPGroupMember`] → such users
  get `user-not-in-selection-group` even though SharePoint might accept them.
  Accepted for V1, because false errors are safer than false successes.
  Documented.
- [Term store reads need term store read permissions, which an app
  registration may lack] → `schema-discovery`/connection checks surface a clear
  permission error before validation.
- [Lookup lists that change between validation and write] → a deleted lookup
  item makes the write fail for affected records (`Failed`). Not prevented.
- [User ensure is a write in an otherwise insert-only tool] → only in real
  imports, after confirmation, listed in the report. `import-safety` must
  name this exception.

## Migration Plan

None. This is greenfield code.

## Open Questions

- The exact cap for prefetching lookup lists (5,000) may be tuned after
  performance tests. This does not change behavior, only round trips.

## Implementation notes (2026-12-10)

- **Where resolution runs:** in the conversion stage, not in validation.
  Resolvers register in the converter registry
  (`Register-ImportValueConverter -RequiresConnection -Resolver <bulk resolver>`);
  their converter is the shared `ConvertTo-ImportResolvedFieldValue`. The
  conversion stage runs before validation and before any write, in dry runs
  too, so the guarantee of "Resolution before any write" holds unchanged.
- **Two phases (D1):** `Initialize-ImportResolution` collects the distinct
  items per resolver field (after multi-value splitting) and calls the bulk
  resolver once; per-record conversion then reads the cache
  (`Invoke-ImportResolution`). A converter called without the first phase
  (for example in a test) resolves through the same cache, so every value is
  still looked up at most once per field and run. The cache
  (`New-ImportResolverCache`) lives in the conversion settings.
- **Pending users (D2):** a picker hit that is not a site user is a
  `SPListImport.PendingUser` value (login name only) with the warning
  `user-will-be-added`. `Complete-ImportUserResolution` runs in the engine
  after the confirmation, right before `Write-ImportRecord`, never in a dry
  run. It calls `New-PnPUser` once per distinct user of `Valid` records,
  replaces the pending values by IDs, and lists the additions in
  `Context.UserAdditions` for the report (import-reporting). A record whose
  user cannot be added is `Failed` with `user-ensure-failed`.
- **People picker:** `clientPeoplePickerResolveUser`, principal type users
  (plus security groups for people-and-groups fields). Only exact matches
  count (resolved entity, or suggestions whose key or e-mail equals the
  value); similar-name suggestions are ignored, so an unknown address is
  `user-not-found`, not `user-ambiguous`.
- **Group names** match the site group's name ignoring case (SharePoint group
  names are unique ignoring case). In a people-only field, a group name is
  `user-identifier-invalid` without loading the groups.
- **Selection group:** the descriptor holds the group ID
  (`UserSelectionGroup`); members come from `Get-PnPGroupMember -Group <id>`.
  A user not yet in the site cannot be a member, so it is
  `user-not-in-selection-group`.
- **Lookup key field types:** Text, Number, Integer, Choice and Counter (ID).
  Run errors: `LookupKeyFieldInvalid` (missing or wrong type) and
  `LookupListNotFound` (lookup list not in the connected site; lookups into
  lists of other subsites are a documented V1 limitation). Numeric keys
  parse source text with the `culture` option, then invariant. The warning
  for a non-indexed key on a large list is a run warning (`Write-Warning`),
  once per field, not a record issue.
- **Term sets (D4):** `Get-PnPTermSet`/`Get-PnPTerm -TermSet` need the term
  group, so the group is found first (`Get-PnPTermGroup -Includes TermSets`),
  then `Get-PnPTerm -TermSet -TermGroup -IncludeChildTerms -IncludeDeprecated`
  loads the tree. Run error `TermSetUnavailable` when the term set is missing
  or the term store cannot be read. Labels are compared after mapping the
  full-width `&` and `"` that SharePoint stores. A path matches the end of a
  term's path, and a single label is a one-segment path, so the anchor needs
  no special path rules. Terms with the same ID (reused terms) count once.
- **Integration tests** (tasks 2.5, 3.3, 4.3) are written in
  `tests/Integration/FieldResolvers.Tests.ps1` but have not run: they need
  the test tenant. They stay unchecked until they have run.
