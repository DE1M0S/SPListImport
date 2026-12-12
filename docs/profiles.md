# Import profiles

An import profile holds the settings of a recurring import, such as the same
weekly export into the same list, so they need not be typed again. It is a
UTF-8 JSON file. Normative behavior: the
[`import-profiles` spec](../openspec/specs/import-profiles/spec.md). Structure:
[`schemas/import-profile.schema.json`](../schemas/import-profile.schema.json)
(JSON Schema 2020-12).

```powershell
Import-SPListData -ProfilePath ./profiles/weekly-projects.json            # dry run
Import-SPListData -ProfilePath ./profiles/weekly-projects.json -Execute   # real import
```

Command-line parameters override profile values.

## Example

This is [`profiles/example.json`](../profiles/example.json), with fictional
data:

<!-- example: profiles/example.json -->
```json
{
  "$schema": "../schemas/import-profile.schema.json",
  "schemaVersion": 1,
  "siteUrl": "https://contoso.sharepoint.com/sites/pmo",
  "listName": "Projects",
  "source": {
    "path": "projects.xlsx",
    "worksheet": "Import",
    "headerRow": 1
  },
  "mapping": {
    "Project Name": "Title",
    "Due Date": "DueDate",
    "Internal notes": null
  },
  "options": {
    "culture": "de-DE",
    "multiValueDelimiter": ";",
    "dateFormats": ["dd.MM.yyyy"],
    "batchSize": 100,
    "continueOnError": true,
    "lookupKeyFields": { "Customer": "CustomerNumber" },
    "duplicateCheckFields": ["Title", "DueDate"]
  }
}
```

With `"$schema"`, editors such as VS Code validate the file and complete key
names while you type. The tool checks the same schema.

## Keys

Every key except `schemaVersion` is optional. Anything a profile leaves out
comes from the command line or from the defaults.

| Key | Type | Default | Meaning |
|---|---|---|---|
| `schemaVersion` | `1` | required | profile format version |
| `siteUrl` | https URL | — | SharePoint site |
| `listName` | string | — | target list (title or URL) |
| `source.path` | string | — | source file; relative to the **profile's directory** |
| `source.format` | string | from the extension | `xlsx`, `csv`, `tsv`, `json`, `xml` |
| `source.worksheet` | string | first worksheet | XLSX only |
| `source.headerRow` | integer ≥ 1 | first non-empty row | |
| `source.delimiter` | one character or `tab` | `,`/`;` detected (CSV), tab (TSV) | |
| `source.encoding` | string | BOM, else strict UTF-8 | e.g. `windows-1252` |
| `source.recordPath` | string | root array (JSON), root's children (XML) | JSON: dot-separated property names, e.g. `export.projects` ([JSON](sources/json.md)); XML: slash-separated element names from the root, e.g. `export/projects/project` ([XML](sources/xml.md)) |
| `mapping` | object | automatic mapping | source field → target internal name, or `null` to skip the field |
| `options.culture` | `invariant` or a name like `de-DE` | `invariant` | numbers and dates in text sources |
| `options.multiValueDelimiter` | non-empty string | `;` | several values in one cell |
| `options.dateFormats` | list of .NET date formats | none | tried before the culture's formats |
| `options.batchSize` | integer 1-1000 | `100` | items per write batch |
| `options.continueOnError` | boolean | `true` | go on after a failed record or batch |
| `options.lookupKeyFields` | object | — | lookup field → field of the lookup list to match values against |
| `options.duplicateCheckFields` | list of internal names | none | fields that identify an existing item |
| `options.suggestionThreshold` | integer 50-100 | `75` | minimum similarity in percent for a mapping suggestion ([mapping](mapping.md#suggestions)) |

Option names and defaults are defined here. What each option does is
described by the stage that uses it (sources, conversion, resolvers,
execution).

### Mapping

```json
"mapping": { "Project Name": "Title", "Internal notes": null }
```

Keys are source field names (column headers), values are target field
**internal** names. `null` excludes the field, even if the automatic mapping
would match it. Without `mapping`, every source field is mapped
automatically.

## Validation

A profile is checked completely before anything else happens: nothing
connects to SharePoint while it is invalid. All problems are reported at
once, each with its JSON pointer:

```text
The import profile 'weekly.json' is invalid (2 errors):
  /foo: Unknown key 'foo'. See docs/profiles.md for the keys a profile may contain.
  /options/batchSize: Must be at least 1.
```

- **Unknown keys are errors** at every level, so a typo such as `batchsize`
  is never ignored silently. The keys inside `mapping` and
  `options.lookupKeyFields` are the only exception, because they are field
  names.
- Error messages never repeat values from the profile.
- The ErrorId is `SPListImport.ProfileInvalid`. The error list is also in
  `$_.Exception.Data['ProfileErrors']` (objects with `Pointer` and `Message`).

To check a profile without importing, run the import as a dry run (the
default). The profile is checked first.

## No dry-run switch

A profile cannot turn a dry run into a real import, or the other way round.
**Only `-Execute` on the command line starts a real import.** A `dryRun` or
`execute` key anywhere outside `mapping` is an error that says so. See
[safety](safety.md).

## No secrets, no authentication settings

Profiles are meant to be shared and kept in version control, so they never
contain passwords, client secrets, tokens, certificates or other
authentication settings (not even a client ID or tenant). Pass these on the
command line (`-ClientId`, `-Tenant`, `-CertificatePath`, ...) or pass an
existing connection with `-Connection`.

Any key outside `mapping` and `options.lookupKeyFields` whose name contains
`password`, `secret`, `token`, `credential`, `apikey`, `accesskey`,
`privatekey`, `connectionstring` or `certificate` is rejected with a dedicated message. Case and separators are
ignored, so `client_secret` and `Api-Key` match too. The value is never
shown. A source column named `Token` in `mapping` is fine.

## Paths

A relative `source.path` is resolved against the directory that contains the
profile, not the current directory. A scheduled task can therefore start
from anywhere:

```text
/data/weekly/profile.json   "source": { "path": "export.xlsx" }
→ reads /data/weekly/export.xlsx, also when started from /home/user
```

Absolute paths are used as given.

## Moving from the layout in the original requirements

The original requirements (req-de.md §6) used a flat layout. Three edits
turn it into a version 1 profile:

1. Add `"schemaVersion": 1`.
2. Move `worksheet` into `"source": { "worksheet": ... }`. The error for a
   top-level `worksheet` says so.
3. Remove `options.dryRun`. Use `-Execute` for a real import instead.

`siteUrl`, `listName`, `mapping`, `options.batchSize` and
`options.continueOnError` keep their names.

## Versions

`schemaVersion` changes whenever the structure changes. Supported versions:
1. A profile with another version is rejected, and the error names the
supported versions.

## Checks

`build/Invoke-Checks.ps1` validates `profiles/*.json` and the test fixtures
with the same validator. You can also run `pwsh ./build/Test-ImportProfiles.ps1`
on its own.
