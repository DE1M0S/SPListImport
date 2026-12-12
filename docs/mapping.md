# Column mapping

The column mapping decides which source column fills which SharePoint field.
It needs no configuration: the importer matches the source columns against
the target list's schema on its own. A manual mapping is only needed where
the automatic match is wrong, ambiguous or missing. Normative behavior: the
[`column-mapping` spec](../openspec/specs/column-mapping/spec.md).

## Automatic matching

Only **writable, supported** fields are candidates. Read-only, hidden and
system fields (for example `ID`, `Created`, `Author`) and field types without
a converter are left out before matching. A source column named `Created`
therefore matches a custom field displayed as "Created", not the system
field.

Each source column goes through three stages. The first stage that finds a
candidate decides; later stages are not tried.

| Stage | Compares the source column with | Example |
|---|---|---|
| 1. internal name | the field's internal name, ignoring case | `DueDate` → `DueDate` |
| 2. display name | the field's display name, ignoring case | `Due Date` → `DueDate` (displayed "Due Date") |
| 3. normalized name | both names after normalization (below) | `due_date` → `DueDate` (displayed "Due Date") |

An internal-name match wins over a display-name match: if `DueDate` is one
field's internal name and another field's display name, the source column
`DueDate` goes to the first field.

### Normalization

Normalization makes names comparable that differ only in spelling details:

1. `_xHHHH_` escapes in SharePoint internal names are decoded
   (`Project_x0020_Lead` → `Project Lead`).
2. Diacritics are folded to the base letter (`ä` → `a`, `é` → `e`), and
   `ß` becomes `ss`.
3. The name is lower-cased (culture-independent).
4. Everything except letters and digits is dropped.

| Name | Normalized |
|---|---|
| `Project_x0020_Lead` | `projectlead` |
| `project lead` | `projectlead` |
| `due_date`, `Due Date` | `duedate` |
| `Fällig am` | `falligam` |
| `Faellig am` | `faelligam` |
| `Straße` | `strasse` |
| `Café` | `cafe` |
| `ID` | `id` |
| `owner.mail` (a [field path](#field-paths)) | `ownermail` |
| `--- / ---` | *(empty: never matches)* |

The rule is language-neutral on purpose: `Fällig am` and `Faellig am` do
**not** match. Map such columns manually.

### Ambiguity and conflicts

Nothing is imported on a guess:

- **Ambiguous:** a source column with more than one candidate in the deciding
  stage (two fields both displayed as "Owner") is not mapped. The warning
  lists the candidates.
- **Conflict:** when several source columns match the same field automatically
  (`Due Date` and `due-date` both match `DueDate`), none of them is mapped.
  The warning names all of them.

Both are warnings: the run goes on without those columns. Resolve them with a
manual mapping.

## Manual mapping

A manual mapping is a table from source column to the target field's
**internal name**. `null` ignores a column. It can come from the `mapping`
object of an [import profile](profiles.md) or from the `-Mapping` parameter:

```json
"mapping": {
  "Status": "ProjectStatus",
  "Lead": "ProjectLead",
  "Internal Notes": null
}
```

```powershell
Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/pmo -List Projects `
    -Mapping @{ Lead = 'ProjectLead'; 'Internal Notes' = $null }
```

- A manual mapping overrides the automatic match for that column. Columns
  without a manual entry are still matched automatically.
- The parameter wins over the profile for the same source column; the
  remaining profile entries still apply.
- Source columns and internal names are compared ignoring case.
- Targets are **internal names only**, because list owners can rename display
  names at any time. A display name is rejected with a suggestion:
  `The source field 'Lead' is mapped to 'Project Lead', which is a display
  name. Mappings use internal names; use 'ProjectLead'.`
  The [field overview](sharepoint-connection.md) of a dry run lists the
  internal names.
- An entry whose source column is not in the source is skipped with a
  warning, so one profile can serve exports that differ slightly.

## Field paths

In [JSON](sources/json.md#nested-objects-path-fields) and
[XML](sources/xml.md#nested-elements-path-fields) sources, a value below the
record is a source field named by its path: `owner.mail`,
`owner.address.city`, or `owner.@id` for an XML attribute. The path is the
source field name everywhere, with the same syntax for both formats:

- **Automatic matching** normalizes it like any name: `owner.mail` becomes
  `ownermail` and matches a list field `OwnerMail` or one displayed as
  `Owner Mail` (stage 3, normalized name).
- **Manual mappings and profiles** use the path as the key:

  ```json
  "mapping": {
    "owner.mail": "ProjectLead",
    "owner.@id": null
  }
  ```

  ```powershell
  Import-SPListData -Path ./projects.json -SiteUrl https://contoso.sharepoint.com/sites/pmo -List Projects `
      -Mapping @{ 'owner.mail' = 'ProjectLead' }
  ```

- The mapping table and the report show the path in the source field
  column.

## Errors and warnings

Errors in the **manual mapping** stop every run, dry run included, before any
value is converted. The error message lists all of them.

| Code | Severity | Meaning |
|---|---|---|
| `mapping-target-not-found` | Error | no field has that internal name |
| `mapping-target-display-name` | Error | the target is a display name; the message suggests the internal name |
| `mapping-target-not-writable` | Error | the target is read-only, hidden, a system field or computed |
| `mapping-target-unsupported` | Error | the target's field type has no converter |
| `mapping-duplicate-target` | Error | two source columns go to the same field, for example a manual mapping `Name` → `Title` while the column `Title` also matches `Title` |

Coverage problems are reported in the dry run, so the whole picture is
visible. A real import (`-Execute`) stops on them before writing.

| Code | Severity | Meaning |
|---|---|---|
| `required-field-unmapped` | Error | a required field has no source column and no default value: every item would be rejected |
| `required-field-unmapped` | Warning | a required field has no source column, but SharePoint fills in its default value |
| `mapping-ambiguous` | Warning | see above |
| `mapping-conflict` | Warning | see above |
| `mapping-source-missing` | Warning | a manual mapping names a column the source does not have |
| `unmapped-source-field` | Warning | a source column matches no writable field and is not imported; if a read-only or unsupported field has that name, the message says so |

Optional fields that receive no column are not an issue; they appear as
`unmapped` rows in the mapping table.

## The mapping table

A dry run shows the mapping as a table on the information stream (tags
`SPListImport`, `FieldMapping`): source columns in source order, then the
writable fields without a source column.

```text
Column mapping: 3 of 5 source field(s) mapped.
Source field Target         Internal name Type     Decided by
------------ ------         ------------- ----     ----------
Due Date     Due Date       DueDate       DateTime display name
Title        Title          Title         Text     internal name
State        Project Status ProjectStatus Choice   profile
Internal     -              -             -        ignored
Extra        -              -             -        unmapped
-            Notes          Notes         Note     unmapped
```

"Decided by" is one of `internal name`, `display name`,
`normalized name (check)`, `profile`, `parameter`, `ignored`, `ambiguous`,
`conflict` or `unmapped`. Normalized matches are marked "(check)" because
they are the most likely to pair the wrong columns; review them before a real
import.

PowerShell displays information records only when asked to, for example
with `-InformationAction Continue` or `$InformationPreference = 'Continue'`.
Warnings and errors are shown regardless.

## Mapping assistance

Three optional helpers make the mapping easier to get right. None of them
changes the automatic matching above, and none writes to SharePoint.
Normative behavior: the
[`mapping-assistance` spec](../openspec/specs/mapping-assistance/spec.md).

### Suggestions

When a source column stays unmapped (or is `ambiguous` or a `conflict`), the
importer looks for similar field names among the writable fields that have no
source column yet. It compares the column name with each field's display
name and decoded internal name, ignoring case, spaces and punctuation, and
treating `ä`/`ae`, `ö`/`oe`, `ü`/`ue` and `ß`/`ss` as equal. Up to three
fields with a similarity of at least 75 % are suggested, best first. Names
shorter than four characters are only suggested when they are equal after
normalization.

The threshold can be changed with `-SuggestionThreshold` or the profile option
`options.suggestionThreshold`: a whole percentage from 50 to 100, default 75.
It is compared with the similarity as it is shown, so a field shown as "75%"
is suggested at threshold 75. Raise it when similar column names (`Cost 1`,
`Cost 2`) produce noise; lower it for heavily abbreviated headers. `100`
suggests only names that are equal after normalization. The threshold used is
recorded in the report's options.

```powershell
# Fewer, closer suggestions
Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -SuggestionThreshold 90
```

A suggestion is never applied on its own. A dry run reports it as a warning
and in the report (section `mappingSuggestions` and a note):

```text
WARNING: mapping-suggestion: Suggestion for the unmapped source field 'Responsible Persn': 'Responsible Person' (ResponsiblePerson, 94%), 'Responsible Team' (ResponsibleTeam, 76%). Not applied: confirm it with -InteractiveMapping or -Mapping @{ 'Responsible Persn' = 'ResponsiblePerson' }.
```

To use a suggestion, add it to `-Mapping` or the profile, or answer it in the
interactive dialog.

### Interactive mapping (`-InteractiveMapping`)

With `-InteractiveMapping`, the importer asks about each unresolved source
column, in source order, after the automatic and manual mapping. For each
column you can accept a suggestion, pick any other free writable field from a
numbered list, ignore the column, or ignore it and all remaining ones. A field
you have picked is not offered again, and neither is a field that
`-Mapping` or the profile already uses: those always take precedence over
the dialog. The answers then go through the same checks as a manual mapping.

The dialog needs a person at the console. In a non-interactive session (for
example `pwsh -NonInteractive`, a scheduled task or CI), the run stops with
`InteractiveHostRequired` before the source is read.

Example: the source has the columns `Title`, `Responsible Persn`,
`Faellig am`, `Proj. Lead`, `Internal Notes` and `Comment`. `Title` matches
on its own; the answers below accept the first two suggestions, pick `Status`
for `Proj. Lead` from the list, ignore `Internal Notes` and then everything
that remains:

```text
PS> Import-SPListData -Path .\projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -InteractiveMapping
[1/5] Source field 'Responsible Persn' is not mapped.

Map source field
Map 'Responsible Persn' to:
[1] 1 Responsible Person  [2] 2 Responsible Team  [O] Other field  [I] Ignore
[A] Ignore all remaining  [?] Help (default is "1"): 1
[2/5] Source field 'Faellig am' is not mapped.

Map source field
Map 'Faellig am' to:
[1] 1 Fällig am  [O] Other field  [I] Ignore  [A] Ignore all remaining  [?] Help (default is "1"): 1
[3/5] Source field 'Proj. Lead' is not mapped.

Map source field
Map 'Proj. Lead' to:
[1] 1 Project Lead  [O] Other field  [I] Ignore  [A] Ignore all remaining  [?] Help (default is "1"): O
    1  Project Lead (ProjectLead, Text)
    2  Responsible Team (ResponsibleTeam, Text)
    3  Status (Status, Text)
Field number (empty to ignore 'Proj. Lead'): 3
[4/5] Source field 'Internal Notes' is not mapped.

Map source field
Map 'Internal Notes' to:
[O] Other field  [I] Ignore  [A] Ignore all remaining  [?] Help (default is "I"): I
[5/5] Source field 'Comment' is not mapped.

Map source field
Map 'Comment' to:
[O] Other field  [I] Ignore  [A] Ignore all remaining  [?] Help (default is "I"): A
```

The mapping table marks these answers as `interactive` or
`ignored (interactive)`, and the report's `options.mapping` lists them like a
manual mapping. The same answers are scripted in
`tests/Unit/Core/MappingAssistance.Tests.ps1` ("applies accept, choose
another, ignore, and ignore all remaining").

### Preview (`-Preview`)

`-Preview` shows the first records as SharePoint would receive them, after
conversion and validation: one row per record with its locator and status,
and one column per mapped field. Values longer than 40 characters are cut off
with `...`, a cell with an error is marked `!` and shows the source value,
and the issues of the shown records follow below the table. `-PreviewCount`
sets the number of records (1 to 1000, default 10).

```text
Preview of 3 record(s) (converted values; '!' marks a field with an error):
Record               Status  Title   ResponsiblePerson         Budget Notes
------               ------  -----   -----------------         ------ -----
projects.csv, line 2 Valid   Kickoff adele@contoso.example.com 100    short
projects.csv, line 3 Invalid Review  lee@contoso.example.com   !n/a   This note is much longer than forty c...
projects.csv, line 4 Valid   Launch  alex@contoso.example.com  300
  projects.csv, line 3 [Budget] Error number-invalid: The value for the number field 'Budget' is not a number in the notation of the culture 'invariant'.
```

The preview is written to the information stream (tags `SPListImport`,
`Preview`) and is shown even without `-InformationAction Continue`. With
`-Execute`, it comes before the confirmation prompt, so you can look at the
data before you agree to write it.

### Saving the mapping as a profile (`-SaveProfile`)

`-SaveProfile <path>` writes the site, the list, the source options you set
(worksheet, header row, delimiter, encoding; not the source path), the
non-secret sign-in settings of the run and the confirmed mapping (from the
profile, `-Mapping` and the dialog) to an import profile. Use it with `-ProfilePath` for the next import of the same kind, and
no question is asked again:

```json
{
  "schemaVersion": 1,
  "siteUrl": "https://contoso.sharepoint.com/sites/Projects",
  "listName": "Projects",
  "mapping": {
    "Responsible Persn": "ResponsiblePerson",
    "Internal Notes": null
  }
}
```

If the run used a client ID, a tenant or a sign-in method (certificate
thumbprint, certificate file or device login), the profile gets
`"schemaVersion": 2` and a `connection` object with them. A certificate file
is saved with its full path. Otherwise, and always when the run used
`-Connection`, the profile stays at version 1 without `connection`, so older
versions of the tool can still read it:

```json
{
  "schemaVersion": 2,
  "siteUrl": "https://contoso.sharepoint.com/sites/Projects",
  "listName": "Projects",
  "connection": {
    "clientId": "00000000-0000-0000-0000-000000000001",
    "tenant": "contoso.onmicrosoft.com",
    "certificatePath": "/data/weekly/import.pfx"
  },
  "mapping": {
    "Responsible Persn": "ResponsiblePerson",
    "Internal Notes": null
  }
}
```

The profile never contains a password, secret or token: the certificate
password stays on the command line (`-CertificatePassword`). It is
validated against the profile schema before it is written. Overwriting an
existing file asks for confirmation; under `-WhatIf` nothing is written.
