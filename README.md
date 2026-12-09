# SPListImport
A tool to import data into SharePoint (Online) lists from structured data

Status: early development. The module skeleton and the `Import-SPListData`
command exist; the pipeline stages are being implemented one OpenSpec change
at a time, so the command does not import data yet. Requirements are specified as OpenSpec changes in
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
