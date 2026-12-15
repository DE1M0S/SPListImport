#Requires -Version 7.4
# The real minimum is 7.4.6, enforced by the manifest (PowerShellVersion);
# #Requires compares only major.minor, so it cannot express the patch level.
# SPListImport module root. Loads the internal stage functions from the
# subfolders into the module scope and defines the public commands,
# Import-SPListData and Export-SPListData. Internal functions are not
# exported (see the manifest).

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

foreach ($folder in 'Core', 'Sources', 'Converters', 'SharePoint', 'Reporting', 'Export') {
    $folderPath = Join-Path $PSScriptRoot $folder
    if (-not (Test-Path -LiteralPath $folderPath)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $folderPath -Filter '*.ps1' -File | Sort-Object Name) {
        . $file.FullName
    }
}

# Loaded as SPListImport.psm1 instead of through the manifest: check the
# PowerShell version and load the pinned modules (src/Core/ModuleDependencies.ps1).
Assert-ImportModuleDependency -ManifestPath (Join-Path $PSScriptRoot 'SPListImport.psd1')

function Import-SPListData {
    <#
    .SYNOPSIS
        Imports records from a structured data file into an existing SharePoint Online list.

    .DESCRIPTION
        Import-SPListData reads a source file (XLSX, CSV, TSV, JSON or XML), reads the
        target list's field schema, maps source fields to list fields,
        converts values by field type, validates every record and writes a
        report.

        By default the command runs as a dry run: nothing is written to
        SharePoint. Only the -Execute switch starts a real import, and a real
        import asks for confirmation (suppress it with -Confirm:$false for
        unattended runs). By default the import only creates new items
        (-WriteMode insert); -WriteMode update and upsert change existing
        items matched by -KeyFields. It never deletes items and never
        changes the list schema.

        Options can come from an import profile (-ProfilePath). A value on the
        command line overrides the profile, and the profile overrides the
        built-in default. Authentication settings are command-line only.

        The command returns one result object with the number of records per
        outcome status (Empty, Invalid, Valid, Unchanged, Created, Updated,
        Failed, Unknown) and
        the report path. A run that cannot complete ends with a terminating
        error whose ErrorId starts with 'SPListImport.'.

    .PARAMETER Path
        Path of the source file. Mandatory unless the profile sets source.path.

    .PARAMETER SiteUrl
        Absolute https URL of the target site, for example
        https://contoso.sharepoint.com/sites/Projects. Not allowed together
        with -Connection.

    .PARAMETER Connection
        An existing PnP connection (from Connect-PnPOnline -ReturnConnection).
        The command uses it and does not open a new connection. Not allowed
        together with -SiteUrl.

    .PARAMETER List
        Title or URL of the target list. Profile key: listName.

    .PARAMETER ProfilePath
        Path of a JSON import profile. Relative source paths in the profile
        are resolved against the profile's directory.

    .PARAMETER Format
        Source format, overriding the file extension: xlsx, csv, tsv, json or
        xml.
        Default: derived from the file extension (case-insensitive).

    .PARAMETER Worksheet
        XLSX only: name of the worksheet to read. Default: the first worksheet.

    .PARAMETER HeaderRow
        Row number (1-based) of the header row. Default: the first non-empty row.

    .PARAMETER Delimiter
        CSV/TSV field delimiter. Default: comma for CSV, tab for TSV.

    .PARAMETER Encoding
        CSV/TSV text encoding. Default: strict UTF-8.

    .PARAMETER RecordPath
        Where the records are in a hierarchical source. JSON: dot-separated
        property names leading to the array of records, for example
        export.projects (default: the root array). XML: slash-separated
        element names from the root element to the record elements, for
        example export/projects/project (default: the root's child elements).

    .PARAMETER Mapping
        Hashtable of source field name to target field internal name, or to
        $null to exclude a source field. Merged key by key over the profile's
        mapping.

    .PARAMETER Culture
        Culture for parsing numbers and dates: 'invariant' or a culture name
        such as de-DE. Default: invariant.

    .PARAMETER MultiValueDelimiter
        Delimiter between values of multi-value fields. Default: ';'.

    .PARAMETER DateFormats
        Additional date format strings to accept when parsing dates.

    .PARAMETER BatchSize
        Number of items per write batch, 1 to 1000. Default: 100.

    .PARAMETER SuggestionThreshold
        Minimum similarity in percent, 50 to 100, for a list field to be
        suggested for an unmapped source column. Default: 75. Suggestions are
        never applied without confirmation.

    .PARAMETER ResolveUserDisplayNames
        Accepts display names (for example 'Adele Vance') in person fields,
        as a SharePoint export writes them. A name resolves only if exactly
        one person has exactly this display name among the site users and in
        the tenant directory; several people with the name cause
        user-ambiguous. The report notes how many values were matched by
        name. Default: off (display names cause user-identifier-invalid).
        -ResolveUserDisplayNames:$false turns off a profile's setting.

    .PARAMETER SharePointExportValues
        Accepts values as a SharePoint list export (Export to Excel) writes
        them: lookup values in the notation 'Label;#ID' become their labels
        (the IDs of the source list are ignored, and each label must match
        an item of the lookup list), ';#' separates the items of multi-value
        fields, and line breaks and spaces at the start or end of single-line
        text are removed with the warning text-trimmed. Default: off.
        -SharePointExportValues:$false turns off a profile's setting.

    .PARAMETER ContinueOnError
        Whether a failed record or batch lets the run continue. Default: $true.

    .PARAMETER LookupKeyFields
        Hashtable of lookup field internal name to the field of the lookup
        list that source values are matched against. Merged key by key over
        the profile.

    .PARAMETER DuplicateCheckFields
        Target field internal names whose combined values must be unique
        among the source records. Default: none.

    .PARAMETER WriteMode
        What a real import may write: insert (create items only), update
        (change existing items only; a record without a matching item is
        an error) or upsert (update a matching item, else create one).
        Updates change only mapped fields that have a value; an empty cell
        keeps the item's value. Default: insert.

    .PARAMETER KeyFields
        Target field internal names that together identify an existing item
        (Text, Number, Integer or single-value Choice fields, all mapped).
        Needed by -WriteMode update and upsert.

    .PARAMETER Execute
        Run a real import that writes list items. Without it the run is a
        dry run. Only this switch can start a real import; no profile value
        can.

    .PARAMETER ReportDirectory
        Directory for the report files. Default: ./reports.

    .PARAMETER ReportRetentionDays
        At the end of the run, remove the report files of earlier runs that
        started more than this many days before this run (at least 1). Only
        files named <runId>.<kind> directly in the report directory are
        removed; the current run and a resumed run are kept. Default: no
        removal. -WhatIf lists the runs instead.

    .PARAMETER ReportRetentionRuns
        At the end of the run, keep only this many newest runs in the report
        directory, this run included (at least 1). Can be combined with
        -ReportRetentionDays; a run is removed if either rule selects it.
        Default: no removal.

    .PARAMETER XlsxReport
        Also write the report as an XLSX workbook (Summary, Records and Issues
        sheets). The JSON and CSV reports are always written.

    .PARAMETER IncludeValuesInReport
        Include source values in report issues. By default reports contain no
        source values.

    .PARAMETER IncludeDetails
        Adds the run's details to the result object: Mapping (every source
        field with its target or none and how it was chosen, plus writable
        target fields without a source field), MappingIssues, TargetFields
        (the writable fields of the list) and Records (one per processed
        record, with status, action, item ID, changed fields, converted
        values and issues). Works for dry runs and real imports. The details
        hold converted values even without -IncludeValuesInReport; they are
        never written to the report or the log, but exporting the result
        object (Export-Csv, ConvertTo-Json) does persist them. Command line
        only, never in a profile.

    .PARAMETER ClientId
        Client ID of the Entra ID app registration used to sign in.

    .PARAMETER Tenant
        Tenant name or ID, for example contoso.onmicrosoft.com.

    .PARAMETER CertificatePath
        Path of a PFX certificate for app-only sign-in.

    .PARAMETER CertificateThumbprint
        Thumbprint of a certificate in the certificate store for app-only sign-in.

    .PARAMETER CertificatePassword
        Password of the PFX certificate, as a SecureString.

    .PARAMETER DeviceLogin
        Sign in with the device code flow.

    .PARAMETER InteractiveMapping
        Asks, for each source field that the automatic mapping left unmapped,
        ambiguous or in conflict, which list field it goes to: a suggested
        field, any other unmapped writable field, or none (ignore). Needs an
        interactive session; fails at once under -NonInteractive. Mappings
        from -Mapping and the profile are never asked about.

    .PARAMETER Preview
        Shows the first records (see -PreviewCount) with their converted
        values and issues after validation, before any confirmation prompt.
        Writes nothing.

    .PARAMETER PreviewCount
        Number of records the preview shows, 1 to 1000. Default: 10.
        Requires -Preview.

    .PARAMETER SaveProfile
        Saves the site, list, source options and the manual mapping
        (including interactive answers) as an import profile at this path.
        No credentials are written. An existing file is only overwritten
        after confirmation.

    .PARAMETER ResumeFrom
        Path of an earlier run's JSON report (<runId>.report.json) to resume
        from. The run reads the same, unchanged source file into the same
        list and processes only the records that report does not mark as
        Created, Updated, Unchanged or Unknown. Source, site, list, source
        options, write mode and key fields default to the report's values; a
        different value stops the run. Still a dry
        run unless -Execute is given. Command line only.

    .PARAMETER IncludeUnknown
        With -ResumeFrom: also process the records whose earlier outcome was
        Unknown. Give it only after checking that their items do not exist
        in the list. Command line only; no profile can set it.

    .EXAMPLE
        Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects

        Dry run: reads projects.xlsx, checks it against the Projects list and
        writes a validation report. No item is created.

    .EXAMPLE
        Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -Execute

        Real import of the same file after reviewing the dry-run report.
        Asks for confirmation, then creates one item per valid record.

    .EXAMPLE
        Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -InteractiveMapping -Preview -SaveProfile ./projects.profile.json

        Dry run that asks about every unmapped column, shows the first 10
        converted records, and saves the confirmed mapping as a profile.

    .EXAMPLE
        Import-SPListData -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json -Execute

        Resumes an import that stopped part-way: processes only the records
        that run did not create, in the same file and list.

    .EXAMPLE
        Import-SPListData -ProfilePath ./profiles/weekly.json -Execute -Confirm:$false

        Unattended real import with all settings from a profile.

    .EXAMPLE
        Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -WriteMode upsert -KeyFields Code

        Dry run of an upsert: shows how many items would be created, how many
        updated and how many are already up to date, matched on the Code field.

    .EXAMPLE
        $r = Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -IncludeDetails
        $r.Records | Where-Object Status -eq 'Invalid' | Out-GridView

        Dry run that returns the records with their converted values and
        issues, and shows the invalid ones in a grid.

    .OUTPUTS
        SPListImport.ImportResult
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High', DefaultParameterSetName = 'Url')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'ShouldProcess is called through $PSCmdlet by Invoke-ImportEngine before the write stage.')]
    [OutputType('SPListImport.ImportResult')]
    param(
        [Parameter(Position = 0)]
        [string] $Path,

        [Parameter(ParameterSetName = 'Url')]
        [string] $SiteUrl,

        [Parameter(Mandatory, ParameterSetName = 'Connection')]
        [PnP.PowerShell.Commands.Base.PnPConnection] $Connection,

        [string] $List,

        [string] $ProfilePath,

        # Source options
        [ArgumentCompleter({
                param($commandName, $parameterName, $wordToComplete)
                $null = $commandName, $parameterName
                & (Get-Module SPListImport) { Get-ImportSourceFormat } | Where-Object { $_ -like "$wordToComplete*" }
            })]
        [string] $Format,

        [string] $Worksheet,

        [ValidateRange(1, [int]::MaxValue)]
        [int] $HeaderRow,

        [string] $Delimiter,

        [string] $Encoding,

        [string] $RecordPath,

        # Mapping, conversion and validation options
        [hashtable] $Mapping,

        [string] $Culture,

        [ValidateNotNullOrEmpty()]
        [string] $MultiValueDelimiter,

        [string[]] $DateFormats,

        [ValidateRange(1, 1000)]
        [int] $BatchSize,

        [bool] $ContinueOnError,

        [hashtable] $LookupKeyFields,

        [string[]] $DuplicateCheckFields,

        [ValidateSet('insert', 'update', 'upsert')]
        [string] $WriteMode,

        [ValidateNotNullOrEmpty()]
        [string[]] $KeyFields,

        [ValidateScript({ $_ -ge 50 -and $_ -le 100 },
            ErrorMessage = 'The suggestion threshold must be from 50 to 100 (percent); {0} is outside this range.')]
        [int] $SuggestionThreshold,

        [switch] $ResolveUserDisplayNames,

        [switch] $SharePointExportValues,

        # Run options
        [switch] $Execute,

        [string] $ReportDirectory,

        [ValidateScript({ $_ -ge 1 }, ErrorMessage = 'The report retention in days must be at least 1; {0} is not allowed.')]
        [int] $ReportRetentionDays,

        [ValidateScript({ $_ -ge 1 }, ErrorMessage = 'The number of report runs to keep must be at least 1; {0} is not allowed.')]
        [int] $ReportRetentionRuns,

        [switch] $XlsxReport,

        [switch] $IncludeValuesInReport,

        [switch] $IncludeDetails,

        # Authentication (command line only, never in profiles)
        [Parameter(ParameterSetName = 'Url')]
        [string] $ClientId,

        [Parameter(ParameterSetName = 'Url')]
        [string] $Tenant,

        [Parameter(ParameterSetName = 'Url')]
        [string] $CertificatePath,

        [Parameter(ParameterSetName = 'Url')]
        [string] $CertificateThumbprint,

        [Parameter(ParameterSetName = 'Url')]
        [securestring] $CertificatePassword,

        [Parameter(ParameterSetName = 'Url')]
        [switch] $DeviceLogin,

        # Mapping assistance and resume
        [switch] $InteractiveMapping,

        [switch] $Preview,

        [ValidateRange(1, 1000)]
        [int] $PreviewCount,

        [string] $SaveProfile,

        [string] $ResumeFrom,

        [switch] $IncludeUnknown
    )

    try {
        # Parameters of features that are not implemented yet stop the run
        # before anything is read (src/Core/ReservedParameters.ps1).
        Assert-ImportParameterImplemented -BoundParameters $PSBoundParameters

        # Interactive mapping needs a console that can answer (mapping-assistance D2).
        if ($InteractiveMapping -and -not (Test-ImportInteractiveHost)) {
            throw (New-ImportError -Name 'InteractiveHostRequired' -Category InvalidOperation `
                    -Message ('-InteractiveMapping needs an interactive session, but this one cannot read input ' +
                        '(for example pwsh -NonInteractive or a scheduled task). Run it in a console, or map the ' +
                        'fields with -Mapping or a profile.'))
        }
        if ($PSBoundParameters.ContainsKey('PreviewCount') -and -not $Preview) {
            throw (New-ImportError -Name 'OptionInvalid' -Category InvalidArgument -Message '-PreviewCount only applies together with -Preview.')
        }

        $resumeReport = $null
        if ($PSBoundParameters.ContainsKey('ResumeFrom')) {
            $resumeReport = Read-ImportResumeReport -Path $ResumeFrom
        } elseif ($IncludeUnknown) {
            throw (New-ImportError -Name 'OptionInvalid' -Category InvalidArgument `
                    -Message '-IncludeUnknown only applies to a resume: use it together with -ResumeFrom.')
        }

        $importProfile = $null
        if ($PSBoundParameters.ContainsKey('ProfilePath')) {
            $importProfile = Read-ImportProfile -Path $ProfilePath
        }

        $options = Get-ImportOption -BoundParameters $PSBoundParameters -ImportProfile $importProfile -ResumeReport $resumeReport

        # Required inputs are checked before the source is read.
        $missing = @()
        if (-not $options.source.path) { $missing += 'source path (-Path or profile source.path)' }
        if (-not $options.listName) { $missing += 'target list (-List or profile listName)' }
        if (-not $options.connection.connection -and -not $options.siteUrl) {
            $missing += 'target site (-SiteUrl, -Connection or profile siteUrl)'
        }
        if ($missing) {
            throw (New-ImportError -Name 'MissingInput' -Category InvalidArgument `
                    -Message "Missing required input: $($missing -join '; ').")
        }

        Invoke-ImportEngine -Options $options -Cmdlet $PSCmdlet -ResumeReport $resumeReport
    } catch {
        $PSCmdlet.ThrowTerminatingError($_)
    }
}

function Export-SPListData {
    <#
    .SYNOPSIS
        Exports the items of an existing SharePoint Online list to a CSV, XLSX or JSON file.

    .DESCRIPTION
        Export-SPListData reads the items of a list and writes them to a
        file, in value forms that Import-SPListData reads back to the same
        values with its default options: people as e-mail addresses (login
        name when there is none, site groups by title), lookups as the
        shown value, managed metadata as the full term path
        ('Europe > Germany > Berlin'), dates in ISO 8601 in the site's time
        zone, numbers and booleans culture-independent, and links as
        'address, description'. Export, edit and import again is loss-free.

        The export never changes anything in SharePoint. It writes the file
        only after all items were read and formatted, so a failed export
        leaves no partial file. An existing file is replaced only with
        -Force.

        By default the file has a column for every field the importer can
        write, headed by the field's display name (the internal name when
        the display name is not unique), and all items ordered by ID.
        -Fields and -View select other columns and items.

        The command returns one result object with the path, the format, the
        columns, the number of items and the warnings. A run that cannot
        complete ends with a terminating error whose ErrorId starts with
        'SPListImport.'. Values are never written to the console or logs.

    .PARAMETER SiteUrl
        Absolute https URL of the site, for example
        https://contoso.sharepoint.com/sites/Projects. Not allowed together
        with -Connection.

    .PARAMETER Connection
        An existing PnP connection (from Connect-PnPOnline -ReturnConnection).
        Not allowed together with -SiteUrl.

    .PARAMETER List
        Title, server-relative URL or ID of the list.

    .PARAMETER Path
        Path of the export file. Its directory must exist.

    .PARAMETER Format
        File format, overriding the file extension: csv, xlsx or json.
        Default: derived from the extension (.csv, .xlsx, .json).

    .PARAMETER Fields
        The fields to export, by internal or display name, in this order.
        Any field of the list can be named, read-only ones such as ID or
        Modified included. Default: every field the importer can write, or
        the view's columns with -View.

    .PARAMETER View
        Title or ID of a list view. Exports the items the view shows, in its
        sort order, and its columns unless -Fields is given.

    .PARAMETER MultiValueDelimiter
        CSV and XLSX: the delimiter between the items of a multi-value field.
        JSON uses arrays. Default: ';', as the importer's default.

    .PARAMETER Force
        Replace an existing export file.

    .PARAMETER ClientId
        Client ID of the Entra ID app registration used to sign in.

    .PARAMETER Tenant
        Tenant name or ID, for example contoso.onmicrosoft.com.

    .PARAMETER CertificatePath
        Path of a PFX certificate for app-only sign-in.

    .PARAMETER CertificateThumbprint
        Thumbprint of a certificate in the certificate store for app-only sign-in.

    .PARAMETER CertificatePassword
        Password of the PFX certificate, as a SecureString.

    .PARAMETER DeviceLogin
        Sign in with the device code flow.

    .EXAMPLE
        Export-SPListData -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -Path ./projects.csv -ClientId <client ID>

        Exports every importable field of all items to projects.csv.

    .EXAMPLE
        Export-SPListData -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -Path ./open.xlsx -View 'Open projects'

        Exports the items and columns of the view 'Open projects' to an XLSX
        workbook, using the current PnP connection to the site.

    .EXAMPLE
        Export-SPListData -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -Path ./projects.csv -Fields ID, Title, Code, Status -Force
        Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -WriteMode upsert -KeyFields Code

        Round trip: exports four fields, replacing an earlier file; after
        editing the file, a dry run of an upsert matched on Code shows
        which items would change. ID is read-only and is not imported.

    .OUTPUTS
        SPListImport.ExportResult
    #>
    [CmdletBinding(DefaultParameterSetName = 'Url')]
    [OutputType('SPListImport.ExportResult')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Url')]
        [string] $SiteUrl,

        [Parameter(Mandatory, ParameterSetName = 'Connection')]
        [PnP.PowerShell.Commands.Base.PnPConnection] $Connection,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $List,

        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [ValidateSet('csv', 'xlsx', 'json')]
        [string] $Format,

        [ValidateNotNullOrEmpty()]
        [string[]] $Fields,

        [ValidateNotNullOrEmpty()]
        [string] $View,

        [ValidateNotNullOrEmpty()]
        [string] $MultiValueDelimiter = ';',

        [switch] $Force,

        # Authentication
        [Parameter(ParameterSetName = 'Url')]
        [string] $ClientId,

        [Parameter(ParameterSetName = 'Url')]
        [string] $Tenant,

        [Parameter(ParameterSetName = 'Url')]
        [string] $CertificatePath,

        [Parameter(ParameterSetName = 'Url')]
        [string] $CertificateThumbprint,

        [Parameter(ParameterSetName = 'Url')]
        [securestring] $CertificatePassword,

        [Parameter(ParameterSetName = 'Url')]
        [switch] $DeviceLogin
    )

    try {
        # Checks before connecting (list-export D1 step 1).
        $exportFormat = Get-ExportFormat -Path $Path -Format $Format
        $fullPath = Resolve-ExportPath -Path $Path -Force:$Force
        $options = New-ExportOption -BoundParameters $PSBoundParameters
        Assert-ImportTargetSite -Options $options

        $engine = @{
            Options             = $options
            Path                = $fullPath
            Format              = $exportFormat
            MultiValueDelimiter = $MultiValueDelimiter
            Force               = $Force
        }
        if ($Fields) { $engine.Fields = $Fields }
        if ($View) { $engine.View = $View }
        Invoke-ExportEngine @engine
    } catch {
        $PSCmdlet.ThrowTerminatingError($_)
    }
}

Export-ModuleMember -Function 'Import-SPListData', 'Export-SPListData'
