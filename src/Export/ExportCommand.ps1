# List export (list-export): the checks before connecting and the export's
# short pipeline (design D1): check -> connect and read the schema -> read
# items -> format and write.
#
# Read-only towards SharePoint: only read cmdlets are called. Values are
# never written to the console, logs or warnings (D11).

$script:ExportFormats = @('csv', 'xlsx', 'json')

# Parameters of Export-SPListData that become the options object the
# connection code reads (siteUrl, listName, connection.*).
$script:ExportConnectionParameters = @(
    'SiteUrl', 'List', 'Connection', 'ClientId', 'Tenant', 'CertificatePath',
    'CertificateThumbprint', 'CertificatePassword', 'DeviceLogin'
)

function Get-ExportFormat {
    # The export format: -Format, else the file extension (case-insensitive).
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Path, [string] $Format)

    if ($Format) { return $Format.ToLowerInvariant() }
    $extension = [System.IO.Path]::GetExtension($Path).TrimStart('.').ToLowerInvariant()
    if ($extension -in $script:ExportFormats) { return $extension }
    $shown = if ($extension) { "'.$extension'" } else { 'no extension' }
    throw (New-ImportError -Name 'ExportFormatUnknown' -Category InvalidArgument -TargetObject $Path `
            -Message ("The export file '$Path' has $shown. Supported formats: $($script:ExportFormats -join ', '). " +
            'Use one of these extensions or -Format.'))
}

function Resolve-ExportPath {
    <#
    .SYNOPSIS
        The full path of the export file. Stops when its directory does not
        exist, when the path is a directory, or when the file exists without
        -Force (list-export "Existing files are kept").
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Path, [switch] $Force)

    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $directory = [System.IO.Path]::GetDirectoryName($full)
    if ($directory -and -not [System.IO.Directory]::Exists($directory)) {
        throw (New-ImportError -Name 'ExportDirectoryNotFound' -Category ObjectNotFound -TargetObject $full `
                -Message "The directory of the export file '$full' does not exist.")
    }
    if ([System.IO.Directory]::Exists($full)) {
        throw (New-ImportError -Name 'ExportPathIsDirectory' -Category InvalidArgument -TargetObject $full `
                -Message "The export path '$full' is a directory. Give a file name, for example projects.csv.")
    }
    if ([System.IO.File]::Exists($full) -and -not $Force) {
        throw (New-ImportError -Name 'ExportFileExists' -Category ResourceExists -TargetObject $full `
                -Message "The export file '$full' already exists. It was not changed. Use -Force to replace it.")
    }
    $full
}

function New-ExportOption {
    # The options object for the connection code: the import's defaults
    # with siteUrl, listName and connection.* from the command line.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $BoundParameters)

    $bound = @{}
    foreach ($name in $script:ExportConnectionParameters) {
        if ($BoundParameters.Keys -contains $name) { $bound[$name] = $BoundParameters[$name] }
    }
    Get-ImportOption -BoundParameters $bound
}

function Invoke-ExportEngine {
    <#
    .SYNOPSIS
        Runs an export after the pre-connection checks: connects, reads the
        schema (view permission only), selects the fields, reads and
        formats the items, writes the file and returns the result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Options,
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Format,
        [string[]] $Fields,
        [string] $View,
        [Parameter(Mandatory)] [string] $MultiValueDelimiter,
        [switch] $Force
    )

    $context = @{ Options = $Options; Connection = $null; Schema = $null; AuthenticationMethod = $null }
    $context.Connection = Connect-ImportTarget -Context $context
    Get-ImportTargetSchema -Context $context -Purpose Export
    $schema = $context.Schema

    $viewInfo = $null
    if ($View) { $viewInfo = Get-ExportView -Context $context -View $View }

    $selected = if ($Fields) { @(Select-ExportField -Schema $schema -Name $Fields) }
    elseif ($viewInfo) { @($viewInfo.Fields) }
    else { @(Select-ExportField -Schema $schema) }
    if ($selected.Count -eq 0) {
        throw (New-ImportError -Name 'ExportNoFields' -Category InvalidArgument -TargetObject $Options.listName `
                -Message "There is no field to export from the list '$($Options.listName)'. Name the fields with -Fields.")
    }
    $columns = @(Get-ExportColumn -Schema $schema -Field $selected)

    $settings = New-ExportFormatSetting -Context $context
    $rows = [System.Collections.Generic.List[object]]::new()
    $pageSize = $script:ExportPageSize
    foreach ($item in @(Read-ExportItem -Context $context -Field $selected -View $viewInfo)) {
        $rows.Add((ConvertTo-ExportRow -Item $item -Column $columns -Settings $settings))
        if ($rows.Count % $pageSize -eq 0) {
            Write-Progress -Activity 'Exporting list items' -Status "$($rows.Count) item(s) read"
        }
    }
    Write-Progress -Activity 'Exporting list items' -Completed

    Write-ExportFile -Path $Path -Format $Format -Column $columns -Row $rows.ToArray() `
        -Settings $settings -MultiValueDelimiter $MultiValueDelimiter -Force:$Force

    $warnings = @($settings.Warnings)
    foreach ($group in @($warnings | Group-Object Code, Field)) {
        $first = $group.Group[0]
        $count = if ($group.Count -gt 1) { " ($($group.Count) items)" } else { '' }
        Write-Warning "$($first.Message)$count"
    }
    $listTitle = $schema.List.Title
    Write-Information ("Exported $($rows.Count) item(s) with $($columns.Count) column(s) from the list '$listTitle' " +
        "to '$Path' ($Format), $($warnings.Count) warning(s).") -Tags 'SPListImport', 'ExportSummary'

    [pscustomobject]@{
        PSTypeName = 'SPListImport.ExportResult'
        Path       = $Path
        Format     = $Format
        SiteUrl    = $schema.SiteUrl
        List       = $listTitle
        View       = if ($viewInfo) { $viewInfo.Title } else { $null }
        Columns    = @($columns | ForEach-Object {
                [pscustomobject]@{ Header = $_.Header; InternalName = $_.Field.InternalName; Type = $_.Field.Type }
            })
        ItemCount  = $rows.Count
        Warnings   = $warnings
    }
}
