# CSV and TSV source adapters. Implemented by add-tabular-source-adapters.

function Get-CsvSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Path `
            -Message "The CSV adapter is not implemented yet (change add-tabular-source-adapters). Options: $($Options.Count)")
}

function Read-CsvSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Path `
            -Message "The CSV adapter is not implemented yet (change add-tabular-source-adapters). Options: $($Options.Count)")
}

function Get-TsvSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    Get-CsvSourceInfo -Path $Path -Options $Options
}

function Read-TsvSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options)
    Read-CsvSource -Path $Path -Options $Options
}
