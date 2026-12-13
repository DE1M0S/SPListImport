# Safety guarantees

SPListImport writes into lists that people depend on. These guarantees hold
for every import, and each of them is checked by automated tests.
Normative behavior: the `import-safety` spec
(`openspec/changes/add-import-safety-guarantees/specs/` until the change is
archived, then `openspec/specs/import-safety/`).

| Guarantee | What it means | Tested by |
|---|---|---|
| Writes limited to the write mode | `-WriteMode insert` (the default) only creates items; `update` and `upsert` also change existing items matched by `-KeyFields`, only in mapped fields with values. No delete, no new or changed lists, fields, content types or views. | an architecture test that scans `src/` for changing PnP cmdlets; runs with every update/delete/schema cmdlet mocked to fail; the integration snapshot tests for insert and upsert |
| Dry run by default | Without `-Execute`, nothing is written. A profile cannot turn a dry run into a real import. | dry-run tests with every write cmdlet mocked to fail; profile tests |
| Confirmation | A real import asks before the first write, naming the write mode and how many items it creates and updates. | tests that decline, confirm, use `-Confirm:$false` and `-WhatIf` |
| Validation first | Every record is validated before the first item is created; invalid records are never written. | a test with 1000 records whose last one is invalid |
| No secrets | Profiles, reports and console output never contain passwords, tokens, client secrets or keys. | profile, connection and report tests that search all output and files |
| Minimal personal data | Messages name the row, the field and an issue code, not the values. | a test that searches all output and report files for the source values |
| No silent duplicates | A re-run can detect records that already exist, and the prompt says how many items the list has. | duplicate detection and prompt tests |
| Out-of-scope targets refused | Document libraries and attachments are refused. | refusal tests |

## Writes limited to the write mode

| Write mode | Creates items | Changes items | Deletes items |
|---|---|---|---|
| `insert` (default) | yes | no | never |
| `update` | no | the item matched by the key fields | never |
| `upsert` | for records without a match | the item matched by the key fields | never |

In `insert` mode the importer creates items with `Add-PnPListItem` and
nothing else changes list content. In `update` and `upsert` mode it also
calls `Set-PnPListItem`, for matched items only, with only the mapped fields
whose value differs from the item's (see
[import execution](import-execution.md#updating-existing-items)). Every
update is listed with its old and new value in the run's updates file (see
[reports](reports.md)), so it can be undone by hand. V1 was insert-only; the
convention was rewritten in the change `add-upsert`.
 A source column without a matching field is reported as not
imported; the importer never creates a field. Read-only, computed and system
fields are never written (see [mapping](mapping.md)).

The architecture test lists exactly which changing PnP cmdlets the code may
call, and where:

| Cmdlet | Only in | Why |
|---|---|---|
| `Add-PnPListItem`, `New-PnPBatch`, `Invoke-PnPBatch` | `src/SharePoint/WriteStage.ps1` | creating items |
| `Set-PnPListItem` | `src/SharePoint/WriteStage.ps1` | updating matched items (`update`/`upsert` only) |
| `New-PnPUser` | `src/Converters/UserResolver.ps1` | the user side effect below, real imports only |
| `Invoke-PnPSPRestMethod` | `src/Converters/UserResolver.ps1` | the people picker: resolves a user, changes nothing |

Any other `Set-`, `Remove-`, `New-`, `Add-`, `Clear-`, `Move-` or `Invoke-`
PnP call in `src/` fails the build. `Remove-PnPListItem` is never allowed.

## The one side effect: users added to the site

When a person field refers to a user who has never been used on the site,
SharePoint must add that user to the site's user list before an item can
point to them ("ensure user"). This is standard SharePoint behavior and
grants no permissions. The importer does it only in a real import, after
the confirmation and before the first item is written, and lists those users
in the report (`usersAdded`, plus a note). A dry run never adds a user: it
reports such values with the warning `user-will-be-added`
(see [resolvers](resolvers.md)).

## Explicit execution and confirmation

- A real import needs `-Execute` on the command line. Import profiles have no
  key for it: a profile with `dryRun` or `execute` (at any level) is rejected
  ([profiles](profiles.md)).
- With `-Execute`, the command asks before the first write and shows the
  site, the list and the number of items to create:

  ```text
  Performing the operation "Create 120 list item(s)" on target "list 'Projects' at https://contoso.sharepoint.com/sites/pmo".
  ```

  If the list already has items and duplicate detection is off, the question
  says so: `Create 120 list item(s) (the list already has 340 item(s);
  duplicate detection is off, so they are not compared with the source: see
  -DuplicateCheckFields)`.
- Answering no writes nothing; the result then has `IsDryRun = $true`.
  `-Confirm:$false` skips the question for automation. `-WhatIf` gives a dry
  run.

## Validation first

All records are read, converted and validated before the first write, so an
error in the last row is known before anything is created. Only `Valid`
records are written (see [validation](validation.md) and
[execution](import-execution.md)).

## No silent duplicates on re-runs

V1 does not compare the source with the list unless you ask it to:
`-DuplicateCheckFields Title, ProjectCode` (or `options.duplicateCheckFields`
in a profile) reports records that match existing items as
`possible-duplicate` before anything is written. Fields that enforce unique
values are always checked. Without duplicate detection, the confirmation
prompt states how many items the list already has, so a re-run is never
silent. Making the check mandatory was rejected: many lists legitimately get
identical entries.

To finish an interrupted import, `-ResumeFrom <report>` processes only the
records the earlier run did not create ([resume.md](resume.md)). It never
processes a `Created` record again. It refuses a changed source file, a
different list or changed source options before anything is read or
connected. It skips `Unknown` records unless `-IncludeUnknown` states that
you checked the list, and no profile can set that switch (tested in
`tests/Unit/Core/Resume.Tests.ps1`).

## No secrets

- Profiles: keys that look like secrets (`password`, `secret`, `token`,
  `credential`, `apiKey`, `accessKey`, `privateKey`, `connectionString`,
  `certificate…`, at any level, ignoring case and `_`/`-`) are rejected. The
  error names the key's path, never its value. The only exceptions are
  `connection.certificateThumbprint` and `connection.certificatePath` in a
  version 2 profile: non-secret sign-in settings
  ([profiles](profiles.md#sign-in-settings-version-2)). The certificate
  password belongs on the command line ([SharePoint connection](sharepoint-connection.md)).
- Reports record the authentication method by name only; connection settings
  are never copied into them ([reports](reports.md#privacy)).
- Console output never contains the certificate password or tokens.

## Minimal personal data

Issue messages describe the problem without quoting source values, for
example `people.csv, line 2 [Owner] Error user-not-found: The user for the
field 'Owner' was not found.` They never contain values of other fields.
Values appear only with `-IncludeValuesInReport`, and then only the value of
the field an issue is about. The exception is the failed-records file, which
exists to correct and re-import failed records ([reports](reports.md#privacy)).

## Out-of-scope targets

- A document library as the target stops the run with
  `SPListImport.ListIsLibrary`, right after the list is read and before any
  record is converted, validated or written.
- Attachments are not supported: a column mapped to the `Attachments` field
  stops the run (`SPListImport.MappingInvalid`), and a column that is merely
  named `Attachments` is not imported (warning). Both messages say that
  attachments are not supported.

## Integration test

`tests/Integration/ImportSafety.Tests.ps1` imports 20 records into the test
list and compares a snapshot of every item that existed before the run (ID,
`Modified` and all field values) with the list afterwards: the old items must
be identical and exactly the 20 new IDs must have been added. See
[`tests/Integration/README.md`](../tests/Integration/README.md).
