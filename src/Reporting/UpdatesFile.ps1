# Updates file (import-reporting "Updates file holds old and new values",
# item-update design D6): after an executing run with Updated records, one
# CSV row per changed field with the value read during validation and the
# value written, so that an update can be undone by hand.
#
# <runId>.updates.csv, UTF-8 with BOM, comma-separated. Like the
# failed-records file it holds values whether or not values are opted in;
# it is written only locally, next to the reports, and report retention
# removes it with its run. It can contain personal data (docs/reports.md).

$script:UpdatesFileColumns = @('RunId', 'Locator', 'ItemId', 'Field', 'OldValue', 'NewValue')

function Write-ImportUpdatesFile {
    <#
    .SYNOPSIS
        Writes the updates file after an executing run with at least one
        Updated record. Returns its path, or $null when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context)

    if ($Context.IsDryRun) { return $null }
    $records = @($Context.Records | Where-Object { $_.Status -eq 'Updated' })
    if ($records.Count -eq 0) { return $null }

    $rows = foreach ($record in $records) {
        foreach ($change in @($record.Changes)) {
            if ($null -eq $change) { continue }
            $new = if ($record.Values.Contains($change.Field)) { $record.Values[$change.Field] } else { $change.New }
            [pscustomobject][ordered]@{
                RunId    = $Context.RunId
                Locator  = $record.Locator.Display
                ItemId   = "$($record.ItemId)"
                Field    = $change.Field
                OldValue = Format-ImportChangeValue $change.Old
                NewValue = Format-ImportChangeValue $new
            }
        }
    }
    Write-ImportCsvFile -Context $Context -Kind 'updates.csv' -Columns $script:UpdatesFileColumns -Rows @($rows)
}
