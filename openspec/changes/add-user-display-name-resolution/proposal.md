# Proposal

## Why

The first full dry run against a real tenant (2026-12-14) found about 1,300
invalid values in each of two person fields. The source was a SharePoint
list exported to Excel, and that export writes people as **display names**
(`Adele Vance`), not as e-mail addresses. The user resolver rejects display
names by design (`user-identifier-invalid`), because two people can have the
same name. So every record of a typical SharePoint-to-SharePoint migration
fails on its person fields, and the only workaround is to rewrite the source.

Display names can be resolved safely when the match is **exact** and
**unambiguous**, and when the user asks for it explicitly. That is the
common case in a migration between sites of the same tenant.

## What Changes

- New option `resolveUserDisplayNames` (profile `options`, boolean, default
  `false`) and switch `-ResolveUserDisplayNames`. The user chose opt-in on
  2026-12-14. Without it, nothing changes: display names still cause
  `user-identifier-invalid`.
- With the option, a person value that is not an e-mail address, UPN, claims
  login name or (where allowed) site group name is treated as a display name:
  - it is looked up among the **site users** by exact display name (ignoring
    case and surrounding spaces);
  - it is looked up in the **tenant directory** through SharePoint's people
    picker, the same read-only API the resolver already uses. Only exact
    display-name matches count; the picker's similar-name suggestions are
    ignored. The user chose "site and directory" on 2026-12-14.
  - Exactly one distinct person across both sources resolves the value.
    Several cause `user-ambiguous`, and none causes `user-not-found`.
  - A person found only in the directory is valid with the existing warning
    `user-will-be-added`, as for e-mail addresses today.
- The report notes how many person values were matched by display name, and
  how many distinct names that was, without listing the names. This keeps
  name matching traceable in a GMP-regulated migration.
- Docs: `docs/resolvers.md` (people), `docs/profiles.md` (option), README
  (troubleshooting row for `user-identifier-invalid`).

Out of scope:

- Fuzzy or partial name matching, or reordering names (`Vance, Adele` vs
  `Adele Vance`). Only the display name exactly as stored matches.
- Interactive disambiguation of ambiguous names.
- Resolving display names in lookup or other field types.
- Mapping tables from names to e-mail addresses (could be a later change).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `field-resolvers`: "User identifiers" mentions the option. New
  requirements "User display names on request", "Display name
  ambiguity" and "Display name matches noted in the report". The
  capability's delta is still in the active change `add-field-resolvers`
  (waiting for the tenant), so this change is archived after it.
- `import-profiles`: new requirement "User display name option".

## Impact

- Code: `src/Converters/UserResolver.ps1` (display-name index of site users,
  people picker matching on display text), `src/Core/Options.ps1`,
  `src/SPListImport.psm1` (switch, help), `schemas/import-profile.schema.json`,
  report notes in `src/Reporting/ImportReport.ps1`, unit tests with PnP
  mocks, and an integration test against the test list.
- Safety guarantees: writes limited to the write mode, the dry-run default
  and validation-first are unchanged. The risk is assigning a person by name
  instead of by identifier. It is limited by the opt-in, by exact matching,
  by treating any second match in either source as ambiguous, and by the
  report note.
- Privacy: issue messages still never contain the value (field-resolvers
  "Personal data in issue messages"). The report note gives counts only.
- Historical requirements: extends req-de.md FR-05 (person fields).
