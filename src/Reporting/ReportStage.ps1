# Report stage. Implemented by add-import-reporting.

function Write-ImportReport {
    # Stage 7: write the report files. Returns the path of the main report.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.run.reportDirectory `
            -Message 'Reporting is not implemented yet (change add-import-reporting).')
}
