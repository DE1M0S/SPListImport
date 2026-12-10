# Run output (dry-run "Dry run output"): what a run did, as data for the
# report stage (import-reporting) and the console. The same shape for a dry
# run and a real import, so the two can be compared.
#
# RunOutput
#   IsDryRun, Counts { Total, Empty, Valid, Invalid, Created, Failed, Unknown }
#   Mapping  : rows { SourceField, TargetInternalName, TargetDisplayName, TargetType }
#   Records  : { Locator, Status, ItemId, Values (converted, ordered), Issues }

function New-ImportRunOutput {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $counts = [ordered]@{ Total = @($Context.Records).Count }
    foreach ($status in 'Empty', 'Valid', 'Invalid', 'Created', 'Failed', 'Unknown') {
        $counts[$status] = @($Context.Records | Where-Object Status -EQ $status).Count
    }
    $mapping = @(if ($Context.Mapping) {
            foreach ($row in @(Get-ImportMappedRow -Mapping $Context.Mapping)) {
                [pscustomobject]@{
                    SourceField        = $row.SourceField
                    TargetInternalName = $row.TargetInternalName
                    TargetDisplayName  = Get-ObjectPropertyValue $row 'TargetDisplayName'
                    TargetType         = $row.TargetType
                }
            }
        })
    $records = @(foreach ($record in $Context.Records) {
            [pscustomobject]@{
                Locator = $record.Locator
                Status  = $record.Status
                ItemId  = Get-ObjectPropertyValue $record 'ItemId'
                Values  = Get-ObjectPropertyValue $record 'Values'
                Issues  = @($record.Issues)
            }
        })
    [pscustomobject]@{
        PSTypeName = 'SPListImport.RunOutput'
        IsDryRun   = [bool] $Context.IsDryRun
        Counts     = [pscustomobject] $counts
        Mapping    = $mapping
        Records    = $records
    }
}

function Write-ImportRunSummary {
    # Console summary of a dry run: counts, issues with locators
    # (Information), and - only with the values opt-in (-IncludeValuesInReport,
    # import-reporting D5) - each record's converted values (Verbose).
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Output, [switch] $IncludeValues)
    $counts = $Output.Counts
    Write-Information -MessageData ("Dry run: {0} record(s) read: {1} valid, {2} invalid, {3} empty. Nothing was written." -f
        $counts.Total, $counts.Valid, $counts.Invalid, $counts.Empty) -Tags 'SPListImport', 'DryRun'
    foreach ($record in $Output.Records) {
        if ($record.Status -eq 'Empty') { continue }
        if ($IncludeValues -and $record.Values) {
            $pairs = foreach ($key in $record.Values.Keys) { "$key = $(ConvertTo-ImportFailedRecordText -Value $record.Values[$key] -Delimiter '; ')" }
            Write-Verbose "$($record.Locator.Display): $($record.Status); $($pairs -join ', ')"
        }
        foreach ($issue in $record.Issues) {
            $field = if ($issue.Field) { " [$($issue.Field)]" } else { '' }
            Write-Information -MessageData "$($record.Locator.Display)$field $($issue.Severity) $($issue.Code): $($issue.Message)" -Tags 'SPListImport', 'DryRun', 'Issue'
        }
    }
}
