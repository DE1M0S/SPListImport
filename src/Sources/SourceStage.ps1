# Read stage: source checks and reading records.
#
# Assert-ImportSource runs before anything else touches the source or
# SharePoint (import-command: "Early failure before connecting").
# Read-ImportSource is a stub until add-source-adapter-architecture and
# add-tabular-source-adapters implement the adapters.

# V1 formats by file extension (tabular-sources). V2 adds json, V3 xml.
$script:SourceFormatByExtension = @{
    '.xlsx' = 'xlsx'
    '.csv'  = 'csv'
    '.tsv'  = 'tsv'
}

function Assert-ImportSource {
    <#
    .SYNOPSIS
        Checks that the source exists and its format is supported. Returns the format.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Options
    )

    $path = $Options.source.path
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        throw (New-ImportError -Name 'SourceNotFound' -Category ObjectNotFound -TargetObject $path `
                -Message "The source file '$path' was not found.")
    }

    $format = $Options.source.format
    if (-not $format) {
        $extension = [System.IO.Path]::GetExtension($resolved).ToLowerInvariant()
        $format = $script:SourceFormatByExtension[$extension]
        if (-not $format) {
            throw (New-ImportError -Name 'UnsupportedFormat' -Category InvalidArgument -TargetObject $path `
                    -Message "The source format of '$path' cannot be derived from the extension '$extension'. Supported: $(($script:SourceFormatByExtension.Values | Sort-Object) -join ', '). Use -Format to set it.")
        }
    } elseif ($format -notin $script:SourceFormatByExtension.Values) {
        throw (New-ImportError -Name 'UnsupportedFormat' -Category InvalidArgument -TargetObject $format `
                -Message "The source format '$format' is not supported. Supported: $(($script:SourceFormatByExtension.Values | Sort-Object) -join ', ').")
    }

    $format
}

function Read-ImportSource {
    # Stage 1: read the source into neutral records.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Format `
            -Message 'Reading sources is not implemented yet (change add-tabular-source-adapters).')
}
