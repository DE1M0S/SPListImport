# Proposal

## Why

`Import-SPListData` declares five parameters for features that do not exist
yet: `-InteractiveMapping`, `-Preview` and `-SaveProfile` (`add-mapping-assistance`),
and `-ResumeFrom` and `-IncludeUnknown` (`add-import-resume`). The module
skeleton declared them so that the command's surface was complete from the
start (skeleton design D3), but nothing reads them: they are accepted and
silently ignored.

That is misleading for every one of them, and harmful for one.
`Import-SPListData -ResumeFrom ./reports/<runId>.report.json -Execute` looks
like it continues an interrupted import, but it imports every valid record
again. The records created by the first run are created a second time, which
gives exactly the duplicates the V1 safety guarantees exist to prevent. The
user guide in the README now warns about this, but a warning in the docs is
weaker than a command that refuses.

## What Changes

- Any parameter reserved for a feature that is not implemented yet stops the
  run with the error `SPListImport.ParameterNotImplemented`. The check runs
  before anything else: before the profile is read, before the source is
  read and before any connection. The message names the parameter and the
  feature it is reserved for, and says that it has no effect yet.
- A switch passed as `-Preview:$false` (any reserved switch set to `$false`)
  is not an error, because it asks for nothing.
- No report is written for such a run, because it has not started reading
  the source (consistent with `import-reporting`).
- The help text of each reserved parameter says it is not implemented yet
  and that using it stops the run.
- The two changes that will implement these parameters
  (`add-mapping-assistance`, `add-import-resume`) each get a task to take
  their parameters off the reserved list when they land.
- **BREAKING (minor):** a script that passes one of these parameters today
  runs without error and now stops. Any such script relies on behavior that
  never existed, so failing loudly is the intended outcome.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `import-command`: adds the requirement "Reserved parameters fail until
  implemented". Parameters that the command declares for a later feature
  stop the run before anything is read, instead of being ignored.

## Out of scope

- Implementing mapping assistance or resume (`add-mapping-assistance`,
  `add-import-resume`).
- Removing the parameters from the command. They stay declared, so the
  command's surface and `Get-Help` already show what is planned (skeleton
  design D3).
- Import profile keys: profiles cannot set these options (the `run` options
  have no profile keys), so there is nothing to reject there.

## Impact

- Code: `src/SPListImport.psm1` (the check at the start of
  `Import-SPListData`, and the help text), possibly a small helper in
  `src/Core/`.
- Tests: `tests/Unit/` (each reserved parameter is rejected before the
  profile, the source or SharePoint is touched; a `$false` switch is not).
- Docs: `README.md` (Limitations), `docs/safety.md` if it mentions re-runs.
- Other changes: one task each in `add-mapping-assistance` and
  `add-import-resume`.
- **V1 safety guarantees:** strengthened. Closes a path to duplicate items
  (`-ResumeFrom` with `-Execute` re-imported everything). Insert-only,
  dry-run default and validation-first are unchanged.
