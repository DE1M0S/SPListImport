# Conversion stage (value-conversion): converts the mapped source values of
# every record by target field type into $record.Values. Conversion problems
# become record issues; they never stop the run. Resolvers (field-resolvers)
# run through the same registry: their distinct values are resolved in bulk
# first (Initialize-ImportResolution), so per-record conversion reads a cache.

function ConvertTo-ImportValue {
    # Stage 4: convert source values by target field type.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    $options = $Context.Options
    $timeZone = if ($Context.Schema -and $Context.Schema.TimeZone) { $Context.Schema.TimeZone.TimeZoneInfo } else { $null }
    $settings = New-ImportConversionSetting -Culture $options.options.culture -DateFormats $options.options.dateFormats `
        -MultiValueDelimiter $options.options.multiValueDelimiter -TimeZone $timeZone -Connection $Context.Connection `
        -LookupKeyFields $options.options.lookupKeyFields -ResolveUserDisplayNames ([bool] $options.options.resolveUserDisplayNames) `
        -SharePointExportValues ([bool] $options.options.sharePointExportValues)

    $fieldsByName = @{}
    foreach ($field in @($Context.Schema.Fields)) { $fieldsByName[$field.InternalName] = $field }
    $targets = @(foreach ($row in @(Get-ImportMappedRow -Mapping $Context.Mapping)) {
            [pscustomobject]@{ SourceField = $row.SourceField; Field = $fieldsByName[$row.TargetInternalName] }
        })

    Initialize-ImportResolution -Records @($Context.Records) -Targets $targets -Settings $settings

    $converted = 0
    $withErrors = 0
    $withWarnings = 0
    # Person values matched by display name (user-display-name-resolution D5):
    # the items and their distinct keys; only the two counts leave the stage.
    $displayNameValues = 0
    $displayNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($record in $Context.Records) {
        if ($record.Status -eq 'Empty') { continue }
        $values = [ordered]@{}
        foreach ($target in $targets) {
            $value = if ($record.Fields.Contains($target.SourceField)) { $record.Fields[$target.SourceField] } else { $null }
            $result = ConvertTo-ImportFieldValue -Value $value -Field $target.Field -Settings $settings
            foreach ($issue in $result.Issues) {
                Add-SourceRecordIssue -Record $record -Severity $issue.Severity -Code $issue.Code -Field $issue.Field `
                    -Message $issue.Message -Value $issue.Value
            }
            if ($null -ne $result.Value) { $values[$target.Field.InternalName] = $result.Value }
            foreach ($key in @($result.DisplayNameMatches)) {
                $displayNameValues++
                $null = $displayNames.Add($key)
            }
        }
        $record.Values = $values
        $converted++
        if (@($record.Issues | Where-Object Severity -EQ 'Error').Count -gt 0) { $withErrors++ }
        elseif ($record.Issues.Count -gt 0) { $withWarnings++ }
    }
    $Context.DisplayNameMatches = [pscustomobject]@{ Values = $displayNameValues; DistinctNames = $displayNames.Count }

    Write-Information -MessageData ('Converted {0} record(s) into {1} field(s): {2} with errors, {3} with warnings only.' -f
        $converted, $targets.Count, $withErrors, $withWarnings) -Tags 'SPListImport', 'Conversion'
}
