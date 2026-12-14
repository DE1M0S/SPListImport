# Proposal

## Why

`Import-SPListData` returns a result object with counts per status and the
report path. It does not say *which* records are invalid, *what* their
converted values are, or *how* the columns were mapped. That information
already exists in memory at the end of every run: the dry-run console summary
and the report are built from it. But a caller can only get it by parsing the
report, which by design omits values unless `-IncludeValuesInReport` is set.

Two users need it as data:

- Admins in the console, who want to look at the problem records directly,
  for example
  `$r.Records | Where-Object Status -eq 'Invalid' | Out-GridView`.
- The planned Windows GUI (change `add-gui`), which runs in the same
  PowerShell process. It shows the mapping, lets the user change it, and
  previews the converted records with their issues marked.

## What Changes

- New switch `-IncludeDetails` on `Import-SPListData`. With it, the result
  object also carries:
  - `Mapping`: every source field with its target (or none) and how the
    target was chosen, plus the writable target fields that no source field
    feeds;
  - `MappingIssues`: the mapping warnings and errors;
  - `TargetFields`: the writable fields of the target list (internal name,
    display name, type, required);
  - `Records`: one entry per record, in source order, with locator, status,
    planned action and item ID, changed fields, converted values and issues.
- Without the switch, the result object is unchanged.
- The switch works for dry runs and real imports alike.
- The switch is a command-line parameter only, not a profile option: it
  changes what the caller receives, not how the import runs.
- Docs: `docs/import-execution.md` (result object), help of
  `Import-SPListData`, README (an `Out-GridView` example).

Out of scope:

- Any GUI (change `add-gui`).
- A staged engine API that reruns only mapping, conversion and validation.
- Returning details from a run that aborts with a terminating error. Such a
  run still throws and returns nothing.
- Changing what the report files contain.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `import-command`: new requirements "Detailed result on request",
  "Records in the detailed result" and "Detailed result is not persisted".
  The existing requirement "Result object" is not modified (the active
  change `add-upsert` modifies it). The new requirements add to it.

## Impact

- Code: `src/SPListImport.psm1` (parameter, help), `src/Core/ImportEngine.ps1`
  (result), `src/Reporting/RunOutput.ps1` (full mapping rows, target
  fields), unit tests.
- Safety guarantees: none. The switch reads the run's in-memory state after
  the stages ran. Writes limited to the write mode, the dry-run default and
  validation-first are unchanged.
- Privacy: converted values reach the caller's session without
  `-IncludeValuesInReport`. They are not written to the report, the log or
  any file by this change. The docs warn that exporting the result object
  persists them.
- Historical requirements: groundwork for req-de.md "Phase 4: Optionales
  GUI" (preview of the converted data, errors marked in the preview).
