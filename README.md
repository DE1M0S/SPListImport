# SPListImport

Import rows from Excel, CSV, TSV, JSON or XML files into an **existing SharePoint Online
list**, safely. The tool reads the list's own field definitions and uses them
to match columns, convert values and check every record **before anything is
written**. By default it only **adds** new items. With `-WriteMode update`
or `upsert` it also updates existing items, matched by key columns you
choose. It never deletes items and never changes the list. The opposite
direction works too: `Export-SPListData` writes a list's items to a file
that the importer reads back unchanged.

> **Status: early development.** The V1 pipeline is implemented and covered by
> unit tests with a mocked SharePoint. It has **not yet been run against a
> real tenant**. Try it on a test list first, and always start with a dry run.

## Contents

- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [One-time setup: an app registration](#one-time-setup-an-app-registration)
- [Your first import, step by step](#your-first-import-step-by-step)
- [Common tasks](#common-tasks)
- [Export a list](#export-a-list)
- [Understanding the results](#understanding-the-results)
- [Troubleshooting](#troubleshooting)
- [Limitations](#limitations)
- [Reference documentation](#reference-documentation)
- [Contributing](#contributing)

## How it works

```text
source file ─► read ─► connect ─► list schema ─► column mapping ─► conversion
                                                                      │
                     people, lookups, terms resolved (read-only) ◄────┘
                                      │
                                 validation ─► dry run: report, nothing written
                                      │
                                      └──► -Execute + confirmation:
                                           add (or, with -WriteMode, update)
                                           items for valid records only, report
```

- **Dry run by default.** Without `-Execute`, nothing is written. The dry
  run does all the reading, matching, conversion and validation a real import
  would do, so it predicts exactly which records a real import would write.
- **Schema-driven.** There is no hard-coded mapping. Each column is matched to
  a list field by name, and each value is converted according to that field's
  SharePoint type (number, date, choice, person, lookup, managed metadata, ...).
- **Every record is traceable.** Each run writes a report that says, for
  every source row, whether it was created (with the new item ID), rejected
  (with the reason) or not processed.

## Requirements

- **PowerShell 7.4.6 or later** (Windows, macOS or Linux). CI tests 7.4.6
  and 7.6. On an older version, `Import-Module SPListImport` fails with
  "requires a minimum PowerShell version of '7.4.6'"; update PowerShell
  (from 7.4.0–7.4.5 this is a patch update within the 7.4 LTS line).
- **PnP.PowerShell 3.5.0** and **ImportExcel 7.8.10**, these exact versions.
- **SharePoint Online**, worldwide or in the GCC High, DoD and China
  national clouds (the site URL selects the cloud; see
  [national clouds](docs/sharepoint-connection.md#national-clouds)).
  SharePoint Server is not supported.

  > **Changed:** national-cloud sites (`sharepoint.us`,
  > `sharepoint-mil.us`, `sharepoint.cn`) used to be rejected. They are now
  > accepted, and sign-in goes to the matching cloud.
- An **Entra ID app registration** in your tenant (see
  [below](#one-time-setup-an-app-registration)) and permission to add items
  to the target list.
- The target **list must already exist** with the fields you want to fill.
  Document libraries are not supported.

## Installation

SPListImport is not published to the PowerShell Gallery yet. Install the two
dependencies, then load the module from a clone of this repository:

```powershell
Install-Module PnP.PowerShell -RequiredVersion 3.5.0 -Scope CurrentUser
Install-Module ImportExcel    -RequiredVersion 7.8.10 -Scope CurrentUser

git clone https://github.com/DE1M0S/SPListImport.git
Import-Module ./SPListImport/src/SPListImport.psd1

Get-Help Import-SPListData -Full     # every parameter, with examples
```

If you prefer not to install modules into your user scope, run
`pwsh ./build/Install-Dependencies.ps1` in the clone instead. It installs the
pinned versions into the repository's `.modules/` folder. Then put that folder
on the module path before importing:

```powershell
$env:PSModulePath = "$PWD/.modules$([IO.Path]::PathSeparator)$env:PSModulePath"
Import-Module ./src/SPListImport.psd1
```

Import the manifest (`SPListImport.psd1`), not `SPListImport.psm1`, and do not
import another PnP.PowerShell version first: the manifest loads the pinned
versions. If you import the `.psm1` directly, the module checks and loads them
itself, and stops with a clear error if one is missing or another version is
already loaded. After `git pull`, start a new PowerShell session (or
`Import-Module ./src/SPListImport.psd1 -Force`).

## One-time setup: an app registration

PnP PowerShell no longer offers a shared sign-in app, so every sign-in needs
**your tenant's own app registration**. You pass its client ID with
`-ClientId`. An admin creates it once:

1. In the Microsoft Entra admin center, open **App registrations → New
   registration**, name it (for example "SPListImport") and choose single
   tenant.
2. For **sign-in as a user** (interactive or device code):
   - Under **Authentication**, add the platform *Mobile and desktop
     applications* with the redirect URI `http://localhost`.
   - For device code sign-in, also enable *Allow public client flows*.
   - Under **API permissions → SharePoint → Delegated**, add `AllSites.Write`
     and grant admin consent.
3. For **unattended runs** (app-only, with a certificate), see
   [docs/sharepoint-connection.md](docs/sharepoint-connection.md#the-entra-id-app-registration).
   Client secrets are not supported: SharePoint Online rejects them for
   app-only access.

`Register-PnPEntraIDApp` from PnP PowerShell can create the registration in
one step.

## Your first import, step by step

The examples use a fictional site `https://contoso.sharepoint.com/sites/pmo`
with a list `Projects`, and the placeholder client ID
`00000000-0000-0000-0000-000000000000`. Replace them with your own.

### 1. Prepare the source file

- Put **one header row** above the data. Name the columns like the list's
  fields. The display name (`Due Date`) and the internal name (`DueDate`) both
  match, and so do variations such as `due_date`.
- Use `.xlsx`, `.csv`, `.tsv`, `.txt`, `.json` or `.xml`. Save `.xls` and
  other formats as `.xlsx` or `.csv` first. JSON and XML files need no header
  row (see [JSON and XML files](#json-and-xml-files)).
- A `.txt` file is read as tab-delimited (Excel's "Text (Tab delimited)" and
  "Unicode Text"). For a comma- or semicolon-delimited `.txt` file, add
  `-Format csv`; without it the import stops and says so
  ([details](docs/sources/tabular.md#txt-files)).

  > **Changed:** `.txt` files used to need `-Format`. They are now read as
  > tab-delimited by default; `-Format` still overrides.
- For people, use **e-mail addresses** or login names, not display names
  (two people can have the same name). For a SharePoint export that holds
  display names, `-ResolveUserDisplayNames` resolves exact, unambiguous
  names ([details](docs/resolvers.md#display-names-opt-in)).
- Put several values for a multi-value field in one cell, separated by `;`.
- **Importing a SharePoint list export?** Pass `-SharePointExportValues`
  (often together with `-ResolveUserDisplayNames`). It reads lookup values
  written as `Label;#ID` by their labels, splits multi-value cells at `;#`,
  and removes line breaks at the ends of single-line text
  ([lookups](docs/resolvers.md#sharepoint-export-notation-opt-in),
  [conversion](docs/conversion.md)).

### 2. Run a dry run

```powershell
$site = 'https://contoso.sharepoint.com/sites/pmo'
$app  = '00000000-0000-0000-0000-000000000000'

Import-SPListData -Path ./projects.xlsx -SiteUrl $site -List Projects `
    -ClientId $app -InformationAction Continue
```

A browser window opens for sign-in. Use `-DeviceLogin` on a machine without a
browser.

`-InformationAction Continue` makes PowerShell show the tool's progress
messages. Without it you only see the result object and any warnings.

### 3. Read the dry-run output

The output has four parts, in this order:

1. **Field overview:** every field of the list, and whether the tool can
   write it. Read-only, hidden, system and calculated fields are never
   written.
2. **Column mapping:** which source column goes to which field, and how the
   match was found. Check rows marked `normalized name (check)` carefully,
   because these are the likeliest to pair the wrong columns.
3. **Issues:** one line per problem, with the row it is in, for example
   `projects.xlsx, worksheet Import, row 17 [Status] Error choice-invalid: ...`.
   An **error** keeps that record from being imported. A **warning** does not.
4. **Summary and report:** for example
   `Dry run: 120 record(s) read: 117 valid, 3 invalid, 0 empty. Nothing was written.`,
   followed by the path of the report files in `./reports`.

Messages and reports never quote your data unless you ask for it with
`-IncludeValuesInReport`.

### 4. Fix and repeat

Correct the source file, or adjust the import (see
[Common tasks](#common-tasks)), and run the dry run again until it shows what
you expect. Invalid records are never written, so you can also import the
valid records now and deal with the rest later.

### 5. Run the real import

Add `-Execute` to the same command:

```powershell
Import-SPListData -Path ./projects.xlsx -SiteUrl $site -List Projects `
    -ClientId $app -InformationAction Continue -Execute
```

PowerShell asks for confirmation first. The prompt also warns you if the list
already has items and duplicate detection is off. The tool then creates one
new item per **valid** record and writes a report, for example
`Created 117 item(s); 0 failed; 0 unknown.`

### 6. Check the result

Open the `.records.csv` report in Excel. It has one row per source record,
with its status and, for created records, the new item ID. If any records
failed, the tool also writes a `.failed.csv` file. That file holds those
records with their original values, so you can fix them and import that file
on its own.

## Common tasks

### Map a column by hand

If a column has no match, or the wrong one, map it explicitly to the field's
**internal name**. The field overview of a dry run lists the internal names.
`$null` skips a column.

```powershell
Import-SPListData -Path ./projects.csv -SiteUrl $site -List Projects -ClientId $app `
    -Mapping @{ 'Lead' = 'ProjectLead'; 'Internal notes' = $null }
```

The other columns are still matched automatically. Details:
[docs/mapping.md](docs/mapping.md).

A dry run suggests similar field names for unmapped columns
(`mapping-suggestion` warnings). To answer them at the console, look at the
converted data first and keep the result for next time:

```powershell
Import-SPListData -Path ./projects.csv -SiteUrl $site -List Projects -ClientId $app `
    -InteractiveMapping -Preview -SaveProfile ./projects.profile.json
```

Fields need a similarity of at least 75 % to be suggested. Change it with
`-SuggestionThreshold` (50 to 100), for example `-SuggestionThreshold 90` for
fewer, closer suggestions. See
[Mapping assistance](docs/mapping.md#mapping-assistance).

> **Changed:** the threshold used to be fixed at 75 %. It is now compared
> with the percentage as displayed, so a field shown as "75%" is always
> suggested; before, a few such fields just below 75 % were not.

### Numbers and dates in local notation

Text values (all values from CSV and TSV files) are read with the
**invariant** culture by default, so `1,5` is rejected rather than guessed.
Set the culture of the file, and the date formats it uses if they differ from
that culture's standard formats:

```powershell
Import-SPListData -Path ./projects.csv -SiteUrl $site -List Projects -ClientId $app `
    -Culture de-DE -DateFormats 'dd.MM.yyyy'
```

Values from Excel number and date cells are used as they are. Dates without a
time zone are read as the **site's** local time, not your computer's. Details:
[docs/conversion.md](docs/conversion.md).

### People, lookups and managed metadata

| Field type | Write values as | Example |
|---|---|---|
| Person | e-mail, user principal name or login name | `adele.vance@contoso.example.com` |
| Lookup | the value of the lookup list's shown field, or another key field set with `-LookupKeyFields` | `Contoso Ltd` |
| Managed metadata | a term label, a path of labels, or the term GUID | `Europe > Germany > Berlin` |

These are looked up in SharePoint during the dry run, so unknown users,
missing lookup items and wrong terms show up before anything is written. The
tool never creates terms, lookup items or groups. It does add a person who
exists in your organization but has not used the site yet to the site's user
list, which is what SharePoint itself does when you pick that person. Details:
[docs/resolvers.md](docs/resolvers.md).

### Excel worksheets, header rows and CSV quirks

```powershell
# Worksheet "Data", header in row 3 below a title
Import-SPListData -Path ./projects.xlsx -Worksheet Data -HeaderRow 3 -SiteUrl $site -List Projects -ClientId $app

# Legacy semicolon CSV in Windows-1252
Import-SPListData -Path ./export.csv -Encoding windows-1252 -Delimiter ';' -SiteUrl $site -List Projects -ClientId $app
```

Details: [docs/sources/tabular.md](docs/sources/tabular.md).

### JSON and XML files

A JSON file is read as an array of objects: each object is one record, and
its properties are the columns. An XML file is read as a list of elements:
by default each child element of the root is one record, and its child
elements and its attributes (as `@name`) are the columns. Values deeper down
become columns named by their path, such as `owner.mail` or `owner.@id`, the
same for JSON and XML. If the records sit deeper, name the way to them:

```powershell
# { "export": { "projects": [ { "title": "Alpha", "tags": ["Red", "Blue"] }, ... ] } }
Import-SPListData -Path ./export.json -RecordPath export.projects -SiteUrl $site -List Projects -ClientId $app

# <export><projects><project><title>Alpha</title><tag>Red</tag><tag>Blue</tag></project>...
Import-SPListData -Path ./export.xml -RecordPath export/projects/project -SiteUrl $site -List Projects -ClientId $app
```

Lists such as `["Red", "Blue"]` or repeated `<tag>` elements fill
multi-value fields. Path columns are mapped like any other column, for
example `-Mapping @{ 'owner.mail' = 'ProjectLead' }`. Arrays of objects and
repeated nested elements (several `<phase>` with children) are skipped with
a warning. XML files with a DOCTYPE are refused for security reasons.

> **Changed:** nested objects and elements used to be skipped. Files that
> have them now deliver more columns, which can match list fields
> automatically. Check the dry-run mapping table, and map a column to
> `$null` to keep it out.

Details: [docs/sources/json.md](docs/sources/json.md),
[docs/sources/xml.md](docs/sources/xml.md).

### Avoid importing the same rows twice

Running the same file again would create every item again. Name the fields
that identify an item, and the dry run warns about each record that matches
an existing item or another record:

```powershell
Import-SPListData -Path ./projects.xlsx -SiteUrl $site -List Projects -ClientId $app `
    -DuplicateCheckFields Title, DueDate
```

These are warnings only: the records are still imported if you run with
`-Execute`. Remove the duplicates from the source first. Details:
[docs/validation.md](docs/validation.md#duplicate-detection-opt-in).

### Update existing items

By default the tool only creates items. To change existing items instead,
choose a write mode and name the **key fields** that identify an item, for
example an article number:

```powershell
Import-SPListData -Path ./articles.xlsx -SiteUrl $site -List Articles -ClientId $app `
    -WriteMode upsert -KeyFields ArticleNo
```

`update` changes only items whose key is in the list (a record without a
match is invalid); `upsert` also creates the missing ones. Only mapped fields
with a value are written, and only when the value differs: an empty cell
keeps the item's value, and a record that would change nothing is
`Unchanged` and not written. The dry run and the confirmation prompt show how
many items would be created, updated and left unchanged. After the real
import, `<runId>.updates.csv` lists every changed field with its old and new
value. Items are never deleted. Details:
[docs/import-execution.md](docs/import-execution.md#updating-existing-items).

> **Changed:** the tool used to only create items. The default is still
> `insert`, so existing commands and profiles behave as before.

### Finish an import that stopped part-way

If a real import ended with `Failed`, `Unknown` or not attempted records
(throttling, a timeout, `-ContinueOnError $false`), do **not** run the same
file again. Resume from the run's report instead: it processes only the
records that were not created, and refuses to run if the file changed.

```powershell
Import-SPListData -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json -ClientId $app -Execute
```

`Unknown` records are skipped until you have checked the list and add
`-IncludeUnknown`. To import **corrected** data, edit the run's
`<runId>.failed.csv` and import that file as the source. Details:
[docs/resume.md](docs/resume.md).

### Save the settings of a recurring import in a profile

An import profile is a JSON file with everything except secrets:

```json
{
  "$schema": "../schemas/import-profile.schema.json",
  "schemaVersion": 1,
  "siteUrl": "https://contoso.sharepoint.com/sites/pmo",
  "listName": "Projects",
  "source": { "path": "projects.xlsx", "worksheet": "Import" },
  "mapping": { "Project Name": "Title", "Internal notes": null },
  "options": {
    "culture": "de-DE",
    "dateFormats": ["dd.MM.yyyy"],
    "duplicateCheckFields": ["Title", "DueDate"]
  }
}
```

```powershell
Import-SPListData -ProfilePath ./profiles/weekly.json -ClientId $app            # dry run
Import-SPListData -ProfilePath ./profiles/weekly.json -ClientId $app -Execute   # real import
```

- Values on the command line override the profile.
- `source.path` is relative to the profile's own folder.
- A profile **cannot** start a real import. Only `-Execute` on the command
  line can.
- A profile **cannot** hold passwords, secrets or tokens. Such keys are
  rejected, so profiles are safe to share and to keep in version control.
- A version 2 profile (`"schemaVersion": 2`) can hold the non-secret sign-in
  settings in `connection`: client ID, tenant, and a certificate thumbprint,
  certificate file or device login ([details](docs/profiles.md#sign-in-settings-version-2)).
  `-SaveProfile` writes them too.
- With the `$schema` line, VS Code checks the file and completes key names
  while you type.

Details and every key: [docs/profiles.md](docs/profiles.md).

### Run unattended

Use app-only sign-in with a certificate. A scheduled job has no one to answer
the prompt, so add `-Confirm:$false`:

```powershell
Import-SPListData -ProfilePath ./profiles/weekly.json -Execute -Confirm:$false `
    -ClientId $app -Tenant contoso.onmicrosoft.com -CertificatePath ./import-app.pfx `
    -CertificatePassword (Get-Secret ImportCertPassword)
```

With a version 2 profile that names the client ID, tenant and certificate
([example](profiles/example-unattended.json)), the command line shrinks to
`-ProfilePath`, `-CertificatePassword`, `-Execute` and `-Confirm:$false`.

> **Changed:** profiles used to reject every sign-in setting, including the
> client ID. Version 2 profiles may now hold the non-secret ones; the
> certificate password still never goes into a profile. Version 1 profiles
> work as before.

`-CertificatePassword` takes a `SecureString` only. `Get-Secret` comes from
the SecretManagement module; any `SecureString` source works. On Windows,
`-CertificateThumbprint` uses a certificate from the certificate store instead.
You can also connect yourself with `Connect-PnPOnline -ReturnConnection` and
pass the result with `-Connection`. Details:
[docs/sharepoint-connection.md](docs/sharepoint-connection.md).

### Use the result in a script

`Import-SPListData` returns one object per run:

```powershell
$result = Import-SPListData -ProfilePath ./profiles/weekly.json -ClientId $app -Execute -Confirm:$false
if ($result.Failed -or $result.Unknown) {
    Write-Warning "Check $($result.FailedRecordsPath)"
}
```

With `-IncludeDetails`, the result also holds the mapping, the list's
writable fields and every record with its converted values and issues, so
you can look at the problem rows directly:

```powershell
$r = Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -IncludeDetails
$r.Records | Where-Object Status -eq 'Invalid' | Out-GridView   # Windows; elsewhere Out-ConsoleGridView
```

The records contain values even without `-IncludeValuesInReport`; exporting
the result writes them to a file
([details](docs/import-execution.md#details--includedetails)).

Its properties are `IsDryRun`, the counts (`Empty`, `Invalid`, `Valid`,
`Created`, `Failed`, `Unknown`), `FailedRecordsPath`, `RunId`, `ReportPath`
and `ReportFiles`.

## Export a list

`Export-SPListData` writes the items of a list to a CSV, XLSX or JSON file.
It only reads from SharePoint. Every value is written in a form the importer
reads back to the same value: people as e-mail addresses, lookups as their
shown value, managed metadata as the full term path, dates in ISO 8601 in
the site's time zone.

```powershell
Export-SPListData -SiteUrl $site -List Projects -Path ./projects.xlsx -ClientId $app
```

By default the file has a column for every field the importer can write,
headed by the display name, and all items. `-Fields ID, Title, Status`
picks the columns, and `-View 'Open projects'` exports a view's items and
columns. An existing file is replaced only with `-Force`.

To edit items in Excel and write the changes back, export the list, edit
the file, and import it with a key field:

```powershell
Import-SPListData -Path ./projects.xlsx -SiteUrl $site -List Projects -ClientId $app `
    -WriteMode upsert -KeyFields Code
```

Rows you did not change are reported as `Unchanged`. Details, value forms
and limits: [docs/export.md](docs/export.md).

## Understanding the results

### Record statuses

| Status | Meaning | What to do |
|---|---|---|
| `Empty` | the row has no values | nothing; skipped |
| `Invalid` | at least one error; **never written** | fix the source and import the record again |
| `Valid` | passed every check (dry run) | run with `-Execute` to import it |
| `Unchanged` | matched an item that already has these values (`-WriteMode update` or `upsert`); not written | — |
| `Created` | the item exists; the report has its ID | — |
| `Updated` | the existing item was changed; the report has its ID and the changed fields | check `<runId>.updates.csv` |
| `Failed` | SharePoint rejected the item; nothing was created | see the error; fix and re-import from the `.failed.csv` file |
| `Unknown` | the connection broke at the wrong moment; the item **may or may not** exist | check the list **before** importing it again |
| `NotProcessed` | the run stopped before writing this record (an error, or `-ContinueOnError $false` after a failed batch) | import it again |

The tool never retries `Unknown` records by itself, because a retry could
create a duplicate.

### Report files

Every run writes its report into `./reports` (change it with
`-ReportDirectory`). The file names start with the run ID, for example
`20261209T143012Z-7f3a`, and never overwrite older reports.

| File | Content |
|---|---|
| `<runId>.records.csv` | one row per record: status, item ID, issue codes |
| `<runId>.issues.csv` | one row per issue |
| `<runId>.report.json` | everything, machine-readable |
| `<runId>.failed.csv` | failed and unknown records with their **original values** (real imports only) |
| `<runId>.updates.csv` | every changed field of an updated item, with its **old and new value** (real imports that updated items) |
| `<runId>.report.xlsx` | the same as an Excel workbook, with `-XlsxReport` |

Old reports stay until you remove them. To let each run clean up, use
`-ReportRetentionDays 90` (remove runs older than 90 days) or
`-ReportRetentionRuns 30` (keep the 30 newest runs), or the same keys in a
profile. Only run files directly in the report directory are removed, never
the current or a resumed run; try it with `-WhatIf` first. Use one report
directory per job. Details: [docs/reports.md](docs/reports.md#removing-old-reports-retention).

> **Changed:** report files used to accumulate with no built-in cleanup.
> Retention is opt-in, so nothing is removed unless you set one of the two
> options.

Reports contain no source values unless you pass `-IncludeValuesInReport`.
The `.failed.csv` and `.updates.csv` files are the exceptions, because their
purpose is re-importing and undoing updates. Keep reports private if your data is. Details:
[docs/reports.md](docs/reports.md).

## Troubleshooting

| Message or error ID | Cause and fix |
|---|---|
| "requires a minimum PowerShell version of '7.4.6'" | your PowerShell is older than 7.4.6: update it (`$PSVersionTable.PSVersion` shows the version) |
| `SPListImport.ClientIdRequired` | no `-ClientId` and no existing connection: pass your app registration's client ID |
| `SPListImport.SiteNotSupported` | the URL is not a SharePoint Online site (`https://<tenant>.sharepoint.com/...`, or a [national cloud](docs/sharepoint-connection.md#national-clouds)) |
| `SPListImport.ListNotFound` | check the list title; the URL or ID of the list also works |
| `SPListImport.ListIsLibrary` | the target is a document library; only lists are supported |
| `SPListImport.AddPermissionMissing` | your account (or the app) may not add items to the list |
| `SPListImport.EditPermissionMissing` | `-WriteMode update` or `upsert`, but your account (or the app) may not edit items of the list |
| `SPListImport.ProfileInvalid` | the message lists every problem in the profile, with its location |
| `SPListImport.MappingInvalid` | a manual mapping names a field that does not exist, or uses a display name: use the internal name |
| `SPListImport.MappingIncomplete` | a required field has no source column; map one, or the list must give the field a default value |
| `SPListImport.KeyFieldsMissing` | `-WriteMode update` or `upsert` needs `-KeyFields` (or `options.keyFields` in the profile) |
| `SPListImport.KeyFieldNotIndexed` | the list has more than 5,000 items: index the first key field in the list settings |
| `key-ambiguous` / `key-not-found` | several items have the key, or none has it with `-WriteMode update`: fix the data or the key fields |
| `SPListImport.DelimiterAmbiguous` | the CSV header contains both `,` and `;`: pass `-Delimiter` |
| `SPListImport.ResumeSourceChanged` | the file changed since the run you resume from: import the corrected rows from its `<runId>.failed.csv` instead ([resume](docs/resume.md)) |
| `SPListImport.InteractiveHostRequired` | `-InteractiveMapping` needs a person at the console: run it interactively, or map with `-Mapping` or a profile |
| `SPListImport.TermSetUnavailable` | the term set of a managed metadata field cannot be read: the message names each failed lookup step; run again with `-Verbose` for the full exceptions, or leave the column out with `-Mapping @{ '<column>' = $null }` |
| `SPListImport.DependencyMissing` / "Unable to find type [OfficeOpenXml...]" | ImportExcel or PnP.PowerShell is not installed or not loaded: install the pinned version, and import `src/SPListImport.psd1` |
| "The required module 'PnP.PowerShell' is not loaded" when importing `src/SPListImport.psd1` | the pinned version (`PnP.PowerShell` 3.5.0, `ImportExcel` 7.8.10) is not installed; another version does not count. Run `Install-Module PnP.PowerShell -RequiredVersion 3.5.0 -Scope CurrentUser`, then import in a new session |
| `SPListImport.DependencyVersionConflict` | another PnP.PowerShell (or ImportExcel) version is already loaded: start a new session and import only `src/SPListImport.psd1` |
| `SPListImport.SourceEncodingInvalid` | the file is not UTF-8: pass `-Encoding windows-1252` (or the right encoding) |
| A column is `unmapped` | no field matches its name: map it with `-Mapping`, or ignore it |
| `user-identifier-invalid` | a person was given by display name: use the e-mail address, or pass `-ResolveUserDisplayNames` ([display names](docs/resolvers.md#display-names-opt-in)) |
| `lookup-not-found` for a value with `;#` (for example `Alpha;#17`) | the file is a SharePoint list export: pass `-SharePointExportValues` ([export notation](docs/resolvers.md#sharepoint-export-notation-opt-in)) |
| `text-line-break` | a single-line text value holds a line break. If it is only at the start or end (common in a SharePoint export), `-SharePointExportValues` removes it; otherwise fix the data or map the column to a multi-line field |
| `number-invalid` / `date-invalid` | set `-Culture` (and `-DateFormats`) to the notation of the file |
| `choice-invalid` | the value is not one of the field's choices (the message lists them) |
| Warning "ImportExcel Module Cannot Autosize" on Linux | harmless: the tool does not use autosize |
| No progress output | add `-InformationAction Continue` |

Every issue code is explained in the reference documentation of the stage
that raises it (see below).

## Limitations

The tool deliberately does **not**:

- delete items, clear field values, or sync a list with a file (it creates
  and, with `-WriteMode`, updates items);
- create or change lists, fields, content types or views;
- import into document libraries, or upload attachments;
- import values from arrays of JSON objects or repeated nested XML elements,
  JSON Lines, or XML with a DTD;
- write version history or act as a migration tool.

## Reference documentation

- [Safety guarantees](docs/safety.md): what the tool will never do, and how
  that is tested
- [SharePoint connection](docs/sharepoint-connection.md): sign-in methods,
  app registration, which fields are written
- [Tabular sources](docs/sources/tabular.md): XLSX, CSV and TSV options
- [JSON sources](docs/sources/json.md) and [XML sources](docs/sources/xml.md):
  record path, value mapping, field paths for nested values
- [Import profiles](docs/profiles.md): every key
- [Column mapping](docs/mapping.md), [value conversion](docs/conversion.md),
  [people, lookups and terms](docs/resolvers.md), [validation](docs/validation.md)
- [Resume and failed-records re-import](docs/resume.md): finishing an
  import that stopped part-way, `Unknown` records
- [Dry run and import execution](docs/import-execution.md): batches,
  continue on error, unknown outcomes
- [Reports](docs/reports.md): file formats, privacy, the crash journal
- [Exporting a list](docs/export.md): columns, views, value forms, the
  round trip

## Contributing

- Contributors and AI assistants: start with [`docs/HANDOFF.md`](docs/HANDOFF.md)
  and [`AGENTS.md`](AGENTS.md).
- Workflow and checks: [`CONTRIBUTING.md`](CONTRIBUTING.md).
- Requirements are OpenSpec changes in [`openspec/changes/`](openspec/changes/);
  living specs are in [`openspec/specs/`](openspec/specs/).

License: MIT.
