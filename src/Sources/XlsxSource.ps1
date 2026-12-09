# XLSX source adapter. Implemented by add-tabular-source-adapters.

function Get-XlsxSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Path `
            -Message "The XLSX adapter is not implemented yet (change add-tabular-source-adapters). Options: $($Options.Count)")
}

function Read-XlsxSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Path `
            -Message "The XLSX adapter is not implemented yet (change add-tabular-source-adapters). Options: $($Options.Count)")
}
