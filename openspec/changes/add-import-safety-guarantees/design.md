# Design

## Context

The guarantees cut across `import-command` (the `-Execute` gate), the
`import-execution` writer, `import-profiles` (loading), `field-resolvers`
(user resolution), `record-validation` (duplicate check) and
`import-reporting` (logs). This change specifies them in one place and adds
the enforcement that does not belong to any single stage.

## Goals / Non-Goals

**Goals:**

- Every guarantee can be checked by an automated test.
- Defense in depth: a single bug in one stage should not be enough to break
  a guarantee.

**Non-Goals:**

- Protecting against a malicious user who edits the module code.
- Tenant-side permission management (least-privilege app registration
  belongs to `sharepoint-connection` docs).

## Decisions

### D1: Write allow-list in the SharePoint layer

`src/SharePoint/` is the only place that calls PnP write cmdlets, and the
only one it uses for content is `Add-PnPListItem`. A Pester "architecture
test" scans `src/` for calls to the PnP verbs `Set-`, `Remove-`, `New-`
(except `New-PnPBatch`), `Add-` (except `Add-PnPListItem`), `Clear-`, `Move-`
and `Invoke-PnPSPRestMethod`, and fails if any are found. Rejected: relying on
code review alone.

### D2: ShouldProcess in `Import-SPListData`

`SupportsShouldProcess`, `ConfirmImpact = 'High'`. Before the write stage the
engine calls `$PSCmdlet.ShouldProcess("<list> on <site>", "Create <n> items")`.
With `-WhatIf` the result is equivalent to a dry run. `-Execute` without
confirmation at a default `$ConfirmPreference` prompts. `-Confirm:$false`
skips it. Profiles have no influence on either.

### D3: Secret-like profile keys

Rejected case-insensitively at any nesting level: names containing `password`,
`secret`, `token`, `clientsecret`, `certificatepassword`, `privatekey`,
`apikey`, `accesskey`. Only the key path is reported. Rejected: scanning values
for secret-looking strings, which produces false positives on data mappings.
Certificate *paths* or thumbprints are allowed (they are not secrets) if
`sharepoint-connection` supports them.

### D4: Log sanitizing

Issues carry a code, a field, a locator and a message template. Values are
interpolated only for the issue codes whose template declares the value
necessary (for example `choice-value-not-allowed` shows the offending value
so the user can fix it). The report writer has no access to the full record
when writing a log line. Rejected: a regex scrubber for e-mail addresses,
which is incomplete and would also hide values the user needs.

### D5: Duplicate awareness is an option, enforced by availability

`record-validation` owns the duplicate check (key fields, matching rules).
This capability requires that the check is *available* for every executing
run into a non-empty list. When the check is not enabled, the confirmation
prompt (D2) states the number of existing items in the list, so a re-run is
never silent. Making the check mandatory was rejected: req-de.md §10.6 makes
it optional for V1, and many lists legitimately get repeated, identical
entries.

### D6: The user-registration side effect

PnP resolves person values (e-mail/login) by ensuring the user on the site
when the item is written. That adds the user to the site's hidden user list,
which is a change outside list items. It is unavoidable for person fields,
standard SharePoint behavior, and does not grant permissions. It is therefore
allowed and reported, but never in a dry run (`dry-run` capability).

## Risks / Trade-offs

- [The architecture scan (D1) can be bypassed by dynamic invocation] → this
  is guarded against mistakes, not malice (see Non-Goals).
- [Document-library detection depends on `BaseTemplate` / `BaseType`] →
  checked in schema discovery, with a unit test using a mocked library.

## Migration Plan

None. This is greenfield code. A future upsert change must add MODIFIED
requirements to `import-safety` explicitly. It cannot be implemented only
in the writer, because the D1 architecture test would fail.

## Implementation notes (2026-12-10)

- **Most guarantees already existed** when this change was applied (the
  `-Execute` gate and ShouldProcess from import-command, the library refusal
  in sharepoint-connection, dryRun/secret keys in import-profiles,
  validation-first in the engine, ensure-user only in real imports). This
  change adds the missing pieces and the tests that pin all of them, in
  `tests/Unit/Safety/ImportSafety.Tests.ps1`, plus `docs/safety.md`.
- **D1, deviation:** the allow-list is per file, not "only `src/SharePoint/`":
  `Add-PnPListItem`, `New-PnPBatch` and `Invoke-PnPBatch` only in
  `SharePoint/WriteStage.ps1`; `New-PnPUser` (D6) and
  `Invoke-PnPSPRestMethod` (the read-only people-picker POST) only in
  `Converters/UserResolver.ps1`, where field-resolvers put them. The scan
  parses the files (AST) and flags every other `Set-`/`Remove-`/`New-`/
  `Add-`/`Clear-`/`Move-`/`Invoke-` PnP call, and allowed cmdlets in any
  other file.
- **D2:** the prompt was already there; tests decline it through a test
  `ICommandRuntime` whose `ShouldProcess` answers no (the engine receives the
  cmdlet), which also records the question text.
- **D3:** `execute` joins `dryRun` (same message); `accesskey` and
  `privatekey` join the secret-key pattern.
- **D4, superseded by import-reporting D5:** no message templates with
  value interpolation were added. Issue messages never contain source values
  (the offending value is kept in `Issue.Value`), and values appear only with
  `-IncludeValuesInReport`, and then only for the issue's field. The test
  searches all streams and report files of a run for every source value.
- **D5:** the ShouldProcess action names the existing item count when the
  list has items and `duplicateCheckFields` is empty.
- **D6:** the report now lists `usersAdded` (login name and ID; schema
  updated, still `reportVersion` 1 because no version was released) and a
  note.
- **Library refusal timing:** the archived import-command spec puts reading
  the source before schema discovery, so "stops before reading records" could
  not hold literally. The scenario now says the run stops when the list is
  read, before any record is converted, validated or written.
- **Attachments:** no `Attachments` value can be written (the field type is
  excluded by schema discovery); the mapping messages now say that
  attachments are not supported. An explicit mapping stops the run, a column
  that only matches by name is not imported (warning). Two scenarios added.
- **Found while testing:** with `-WhatIf`, `$WhatIfPreference` reached
  `New-Item`/`Remove-Item` in reporting, so the report directory was not
  created. Report housekeeping now passes `-WhatIf:$false -Confirm:$false`
  (a WhatIf run is a dry run and writes its report).
