# Column mapping

The column mapping decides which source column fills which SharePoint field.
It needs no configuration: the importer matches the source columns against
the target list's schema on its own. A manual mapping is only needed where
the automatic match is wrong, ambiguous or missing. Normative behavior: the
`column-mapping` spec (`openspec/changes/add-column-mapping/specs/` until the
change is archived, then `openspec/specs/column-mapping/`).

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
