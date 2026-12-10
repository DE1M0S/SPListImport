# Mapping stage (column-mapping): runs the mapping engine on the source field
# names and the target schema, reports the result, and stops the run on
# mapping errors before any record is converted.

function Format-ImportMappingTable {
    # Text lines of the dry-run mapping table.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Mapping)

    $rows = @($Mapping.Rows)
    $mapped = @($rows | Where-Object { $_.SourceField -and $_.TargetType })
    "Column mapping: $($mapped.Count) of $(@($rows | Where-Object SourceField).Count) source field(s) mapped."
    $table = $rows | Select-Object @{ n = 'Source field'; e = { if ($_.SourceField) { $_.SourceField } else { '-' } } },
    @{ n = 'Target'; e = { if ($_.TargetDisplayName) { $_.TargetDisplayName } else { '-' } } },
    @{ n = 'Internal name'; e = { if ($_.TargetInternalName) { $_.TargetInternalName } else { '-' } } },
    @{ n = 'Type'; e = { if ($_.TargetType) { $_.TargetType } else { '-' } } },
    @{ n = 'Decided by'; e = { if ($_.Origin -eq 'normalized name') { 'normalized name (check)' } else { $_.Origin } } }
    ($table | Format-Table -AutoSize | Out-String -Width 200).Trim("`r", "`n") -split '\r?\n'
}

function Invoke-ImportMapping {
    <#
    .SYNOPSIS
        Stage 3: maps source fields to target fields into $Context.Mapping.
        Stops with MappingInvalid on invalid manual mappings (every run), and
        with MappingIncomplete on other mapping errors in a real import.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $options = $Context.Options
    $sourceFields = @($Context.SourceFields)
    if ($sourceFields.Count -eq 0) {
        # Fallback: field names of the records, in first-seen order.
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $sourceFields = @(foreach ($record in $Context.Records) {
                foreach ($name in $record.Fields.Keys) { if ($seen.Add($name)) { $name } }
            })
    }

    $mapping = Invoke-ImportColumnMapping -SourceField $sourceFields -Field @($Context.Schema.Fields) `
        -Manual $options.mapping -ManualOrigin $options.run.mappingOrigin
    $Context.Mapping = $mapping

    $runErrors = @($mapping.Issues | Where-Object { $_.Severity -eq 'Error' -and $_.Code -in $script:MappingRunErrorCodes })
    if ($runErrors.Count -gt 0) {
        $lines = $runErrors | ForEach-Object { "  - $($_.Message)" }
        throw (New-ImportError -Name 'MappingInvalid' -Category InvalidArgument -TargetObject $options.listName `
                -Message ("The column mapping is invalid; nothing was converted or written:" + [Environment]::NewLine +
                ($lines -join [Environment]::NewLine)))
    }

    if (-not $options.run.execute) {
        foreach ($line in Format-ImportMappingTable -Mapping $mapping) {
            Write-Information $line -Tags 'SPListImport', 'FieldMapping'
        }
    }
    foreach ($issue in $mapping.Issues) {
        $prefix = if ($issue.Severity -eq 'Error') { 'Mapping error: ' } else { '' }
        Write-Warning "$prefix$($issue.Message)"
    }

    if ($mapping.HasErrors -and $options.run.execute) {
        $lines = $mapping.Issues | Where-Object Severity -EQ 'Error' | ForEach-Object { "  - $($_.Message)" }
        throw (New-ImportError -Name 'MappingIncomplete' -Category InvalidData -TargetObject $options.listName `
                -Message ("The column mapping has errors, so the import stops before writing:" + [Environment]::NewLine +
                ($lines -join [Environment]::NewLine)))
    }
}
