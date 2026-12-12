# Source adapter registry (source-adapters, design D3).
#
# The engine talks only to this registry. Adding a source format means adding
# an adapter file under src/Sources/ and one entry in $script:SourceAdapters
# below (or one Register-ImportSourceAdapter call), nothing else.
#
# Adapter contract (commands are resolved by name when called):
#   Get-<Format>SourceInfo -Path <full path> -Options <source options>
#       -> [pscustomobject] @{ FieldNames = string[] (in order); Details = dictionary }
#   Read-<Format>Source -Path <full path> -Options <source options>
#       -> emits records built with New-SourceRecord (src/Sources/SourceRecord.ps1)
# <source options> is the read-only 'source' section of the options object.

$script:SourceAdapters = [ordered]@{}

function Register-ImportSourceAdapter {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z][a-z0-9]*$')]
        [string] $Format,

        # File extensions including the dot, e.g. '.csv'.
        [string[]] $Extension = @(),

        # Command name or scriptblock implementing Get-<Format>SourceInfo.
        [Parameter(Mandatory)]
        [object] $InfoCommand,

        # Command name or scriptblock implementing Read-<Format>Source.
        [Parameter(Mandatory)]
        [object] $ReadCommand
    )

    $script:SourceAdapters[$Format] = [pscustomobject]@{
        Format      = $Format
        Extensions  = @($Extension | ForEach-Object { $_.ToLowerInvariant() })
        InfoCommand = $InfoCommand
        ReadCommand = $ReadCommand
    }
}

function Unregister-ImportSourceAdapter {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Format
    )

    $script:SourceAdapters.Remove($Format)
}

function Get-ImportSourceFormat {
    # The supported format names, in registration order.
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    @($script:SourceAdapters.Keys)
}

function Resolve-ImportSourceFormat {
    <#
    .SYNOPSIS
        Returns the format for a source: the explicit format if given, else the
        format registered for the file extension (case-insensitive). Throws
        SPListImport.UnsupportedFormat listing the supported formats.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Format
    )

    $supported = @(Get-ImportSourceFormat) -join ', '

    if ($Format) {
        $match = $script:SourceAdapters.Keys | Where-Object { $_ -eq $Format.ToLowerInvariant() }
        if (-not $match) {
            throw (New-ImportError -Name 'UnsupportedFormat' -Category InvalidArgument -TargetObject $Format `
                    -Message "The source format '$Format' is not supported. Supported formats: $supported.")
        }
        return [string] $match
    }

    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    foreach ($adapter in $script:SourceAdapters.Values) {
        if ($extension -and $extension -in $adapter.Extensions) { return $adapter.Format }
    }

    $shown = if ($extension) { "'$extension'" } else { '(none)' }
    throw (New-ImportError -Name 'UnsupportedFormat' -Category InvalidArgument -TargetObject $Path `
            -Message "The source format cannot be derived from the file extension $shown. Supported formats: $supported. Use -Format to choose one.")
}

function Get-ImportSourceAdapter {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Format
    )

    $adapter = $script:SourceAdapters[$Format]
    if (-not $adapter) {
        throw (New-ImportError -Name 'UnsupportedFormat' -Category InvalidArgument -TargetObject $Format `
                -Message "The source format '$Format' is not supported. Supported formats: $(@(Get-ImportSourceFormat) -join ', ').")
    }
    $adapter
}

function Get-ImportSourceInfo {
    # Engine-facing: field names and format details, through the adapter.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Format,
        [System.Collections.IDictionary] $Options = @{}
    )

    $adapter = Get-ImportSourceAdapter -Format $Format
    & $adapter.InfoCommand -Path $Path -Options $Options
}

function Read-ImportSourceRecord {
    # Engine-facing: all records of the source, through the adapter.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $Format,
        [System.Collections.IDictionary] $Options = @{}
    )

    $adapter = Get-ImportSourceAdapter -Format $Format
    & $adapter.ReadCommand -Path $Path -Options $Options
}

# Built-in V1 adapters (add-tabular-source-adapters).
Register-ImportSourceAdapter -Format 'xlsx' -Extension '.xlsx' -InfoCommand 'Get-XlsxSourceInfo' -ReadCommand 'Read-XlsxSource'
Register-ImportSourceAdapter -Format 'csv' -Extension '.csv' -InfoCommand 'Get-CsvSourceInfo' -ReadCommand 'Read-CsvSource'
Register-ImportSourceAdapter -Format 'tsv' -Extension '.tsv', '.tab', '.txt' -InfoCommand 'Get-TsvSourceInfo' -ReadCommand 'Read-TsvSource'
# V2 (add-json-source-adapter).
Register-ImportSourceAdapter -Format 'json' -Extension '.json' -InfoCommand 'Get-JsonSourceInfo' -ReadCommand 'Read-JsonSource'
# V3 (add-xml-source-adapter).
Register-ImportSourceAdapter -Format 'xml' -Extension '.xml' -InfoCommand 'Get-XmlSourceInfo' -ReadCommand 'Read-XmlSource'
