# Run output (dry-run "Dry run output"): what a run did, as data for the
# report stage (import-reporting) and the console. The same shape for a dry
# run and a real import, so the two can be compared.
#
# RunOutput
#   IsDryRun, WriteMode,
#   Counts   : { Total, Empty, Valid, Invalid, Unchanged, Created, Updated,
#              Failed, Unknown, ToCreate, ToUpdate } (ToCreate/ToUpdate: the
#              Valid records by planned action, dry-run "Planned writes")
#   Mapping  : rows { SourceField, TargetInternalName, TargetDisplayName, TargetType }
#   Records  : { Locator, Status, Action, ItemId, ChangedFields,
#              Values (converted, ordered), Issues }

function New-ImportRunOutput {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $counts = [ordered]@{ Total = @($Context.Records).Count }
    foreach ($status in 'Empty', 'Valid', 'Invalid', 'Unchanged', 'Created', 'Updated', 'Failed', 'Unknown') {
        $counts[$status] = @($Context.Records | Where-Object Status -EQ $status).Count
    }
    $counts.ToCreate = @($Context.Records | Where-Object { $_.Status -eq 'Valid' -and (Get-ObjectPropertyValue $_ 'Action') -ne 'Update' }).Count
    $counts.ToUpdate = @($Context.Records | Where-Object { $_.Status -eq 'Valid' -and (Get-ObjectPropertyValue $_ 'Action') -eq 'Update' }).Count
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
                Action  = Get-ObjectPropertyValue $record 'Action'
                ItemId  = Get-ObjectPropertyValue $record 'ItemId'
                ChangedFields = @(Get-ObjectPropertyValue $record 'Changes' | Where-Object { $null -ne $_ } | ForEach-Object { $_.Field })
                Values  = Get-ObjectPropertyValue $record 'Values'
                Issues  = @($record.Issues)
            }
        })
    [pscustomobject]@{
        PSTypeName = 'SPListImport.RunOutput'
        IsDryRun   = [bool] $Context.IsDryRun
        WriteMode  = Get-ImportWriteMode -Options $Context.Options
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
    $mode = Get-ObjectPropertyValue $Output 'WriteMode'
    if (-not $mode -or $mode -eq 'insert') {
        Write-Information -MessageData ("Dry run: {0} record(s) read: {1} valid, {2} invalid, {3} empty. Nothing was written." -f
            $counts.Total, $counts.Valid, $counts.Invalid, $counts.Empty) -Tags 'SPListImport', 'DryRun'
    } else {
        Write-Information -MessageData ("Dry run, write mode {0}: {1} record(s) read: {2} to create, {3} to update, {4} unchanged, {5} invalid, {6} empty. Nothing was written." -f
            $mode, $counts.Total, $counts.ToCreate, $counts.ToUpdate, $counts.Unchanged, $counts.Invalid, $counts.Empty) -Tags 'SPListImport', 'DryRun'
    }
    foreach ($record in $Output.Records) {
        if ($record.Status -eq 'Empty') { continue }
        if ($IncludeValues -and $record.Values) {
            $pairs = foreach ($key in $record.Values.Keys) { "$key = $(ConvertTo-ImportFailedRecordText -Value $record.Values[$key] -Delimiter '; ')" }
            $plan = if ($record.Action -eq 'Update') { " (update item $($record.ItemId))" } else { '' }
            Write-Verbose "$($record.Locator.Display): $($record.Status)$plan; $($pairs -join ', ')"
        }
        foreach ($issue in $record.Issues) {
            $field = if ($issue.Field) { " [$($issue.Field)]" } else { '' }
            Write-Information -MessageData "$($record.Locator.Display)$field $($issue.Severity) $($issue.Code): $($issue.Message)" -Tags 'SPListImport', 'DryRun', 'Issue'
        }
    }
}
