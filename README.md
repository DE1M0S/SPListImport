# SPListImport
A tool to import data into SharePoint (Online) lists from structured data

Status: early development. The V1 pipeline (XLSX/CSV/TSV → existing
SharePoint Online list, dry run by default) is implemented and unit-tested
with mocked SharePoint; it has not yet been verified against a real tenant.
Requirements are specified as OpenSpec changes in
[`openspec/changes/`](openspec/changes/) (living specs: [`openspec/specs/`](openspec/specs/)).

- Contributors and AI assistants: start with [`docs/HANDOFF.md`](docs/HANDOFF.md)
  and [`AGENTS.md`](AGENTS.md).
- Workflow and checks: [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Usage

Requires PowerShell 7.4+ with PnP.PowerShell 3.5.0 and ImportExcel 7.8.10
(see `build/dependencies.psd1`).

```powershell
Import-Module ./src/SPListImport.psd1

# 1. Dry run (the default): reads the file, checks it against the list and
#    writes a validation report. Nothing is written to SharePoint.
Import-SPListData -Path ./projects.xlsx `
    -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects

# 2. Real import after reviewing the report. Asks for confirmation and only
#    creates new items (no updates, no deletes, no schema changes).
Import-SPListData -Path ./projects.xlsx `
    -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -Execute

# Unattended run with settings from an import profile (no secrets in profiles).
Import-SPListData -ProfilePath ./profiles/weekly.json -Execute -Confirm:$false
```

Command-line values override the profile, and the profile overrides the
built-in defaults. Each run returns one result object with the number of
records per status (`Empty`, `Invalid`, `Valid`, `Created`, `Failed`,
`Unknown`) and the report path. Full help: `Get-Help Import-SPListData -Full`.

## Safety

Insert only, dry run by default, confirmation before writing, validation
before the first write, no secrets in profiles or reports: see
[`docs/safety.md`](docs/safety.md) for every guarantee and how it is tested.

## Documentation

- [Safety guarantees](docs/safety.md)
- [Import profiles](docs/profiles.md), [SharePoint connection](docs/sharepoint-connection.md)
- [Column mapping](docs/mapping.md), [value conversion](docs/conversion.md),
  [resolvers](docs/resolvers.md), [validation](docs/validation.md)
- [Dry run and import execution](docs/import-execution.md), [reports](docs/reports.md)
