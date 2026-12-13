# Report stage (import-reporting): writes the run's report files and prints
# their paths. Model, renderers and journal: ImportReport.ps1.

function Write-ImportReport {
    <#
    .SYNOPSIS
        Stage 7: writes the report of the run (completed or aborted), closes
        and deletes the journal of a real import, applies the report
        retention (report-retention), and returns the path of the JSON report.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context,

        # The calling cmdlet, for ShouldProcess on report retention.
        [System.Management.Automation.PSCmdlet] $Cmdlet
    )

    $status = if ($Context['RunStatus'] -eq 'Aborted') { 'Aborted' } else { 'Completed' }
    $model = New-ImportReportModel -Context $Context -Status $status -AbortReason $Context['AbortReason']
    $written = $false
    try {
        $paths = Write-ImportReportFile -Context $Context -Model $model
        $written = $true
    } finally {
        # Keep the journal if the report could not be written: the next run renders it.
        Stop-ImportJournal -Context $Context -Delete:$written
    }
    $Context.ReportFiles = @($paths)

    $counts = $model.counts
    $line = "Report ({0}, {1}): {2} read, {3} empty, {4} invalid, {5} valid, {6} created, {7} failed, {8} unknown, {9} not processed." -f
    $model.run.mode, $model.run.status, $counts.read, $counts.empty, $counts.invalid, $counts.valid, $counts.created,
    $counts.failed, $counts.unknown, $counts.notProcessed
    if ((Get-ImportWriteMode -Options $Context.Options) -ne 'insert') {
        $line = $line.TrimEnd('.') + ", $($counts.updated) updated, $($counts.unchanged) unchanged."
    }
    Write-Information -MessageData $line -Tags 'SPListImport', 'Report'
    if ($Context['FailedRecordsPath']) { $paths = @($paths) + $Context.FailedRecordsPath }
    if ($Context['UpdatesPath']) { $paths = @($paths) + $Context.UpdatesPath }
    foreach ($path in $paths) { Write-Information -MessageData "Report file: $path" -Tags 'SPListImport', 'Report' }

    # After the run's own files are written and closed (report-retention).
    $Context.ReportRetention = Invoke-ImportReportRetention -Context $Context -Cmdlet $Cmdlet
    $paths[0]
}
