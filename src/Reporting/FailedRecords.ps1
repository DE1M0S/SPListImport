# Failed-records file (import-execution, design D4): after an executing run
# with Failed or Unknown records, those records are written to a CSV file
# with their ORIGINAL source values, ready to correct and re-import.
#
# CSV, comma-separated, UTF-8 with BOM (Excel detects the encoding).
# Columns: Locator, Status, IssueCodes, IssueMessages, then one column per
# source field in source order. Lists are joined with multiValueDelimiter.
# The file contains user data by design: it is written only locally, next to
# the reports (git-ignored), and never logged. It is the run's
# <runId>.failed.csv (import-reporting "CSV reports"), the one report file
# that carries source values without the values opt-in.

$script:FailedRecordColumns = @('Locator', 'Status', 'IssueCodes', 'IssueMessages')

function ConvertTo-ImportFailedRecordText {
    # The original source value as text: lists joined with the delimiter.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value, [Parameter(Mandatory)] [string] $Delimiter)
    if ($null -eq $Value) { return '' }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        return (@($Value | ForEach-Object { ConvertTo-ImportInvariantText $_ }) -join $Delimiter)
    }
    ConvertTo-ImportInvariantText $Value
}

function Write-ImportFailedRecord {
    <#
    .SYNOPSIS
        Writes the failed-records CSV after an executing run with Failed or
        Unknown records. Returns its path, or $null when there is none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context)

    if ($Context.IsDryRun) { return $null }
    $records = @($Context.Records | Where-Object { $_.Status -in 'Failed', 'Unknown' })
    if ($records.Count -eq 0) { return $null }

    $options = $Context.Options
    $delimiter = if ($options.options.multiValueDelimiter) { $options.options.multiValueDelimiter } else { ';' }
    $sourceFields = @($Context.SourceFields)
    if ($sourceFields.Count -eq 0) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $sourceFields = @(foreach ($record in $Context.Records) { foreach ($name in $record.Fields.Keys) { if ($seen.Add($name)) { $name } } })
    }
    # A source field with the name of a fixed column gets a suffix.
    $columnNames = [ordered]@{}
    foreach ($name in $sourceFields) {
        $column = if ($name -in $script:FailedRecordColumns) { "$name (source)" } else { $name }
        $columnNames[$name] = $column
    }

    $rows = foreach ($record in $records) {
        $row = [ordered]@{
            Locator       = $record.Locator.Display
            Status        = $record.Status
            IssueCodes    = (@($record.Issues | ForEach-Object { $_.Code }) -join '; ')
            IssueMessages = (@($record.Issues | ForEach-Object { $_.Message }) -join ' | ')
        }
        foreach ($name in $sourceFields) {
            $value = if ($record.Fields.Contains($name)) { $record.Fields[$name] } else { $null }
            $row[$columnNames[$name]] = ConvertTo-ImportFailedRecordText -Value $value -Delimiter $delimiter
        }
        [pscustomobject] $row
    }
    $path = Write-ImportCsvFile -Context $Context -Kind 'failed.csv' -Columns @($script:FailedRecordColumns + @($columnNames.Values)) -Rows @($rows)
    $path
}

# --- Re-import of a failed-records file (import-resume, design D5) ------------

function Test-ImportFailedRecordSource {
    # A source whose first four field names are exactly the fixed columns of
    # a failed-records file (any tabular format: it may have been saved from
    # Excel as a workbook).
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyCollection()] [string[]] $FieldName = @())
    if ($FieldName.Count -lt $script:FailedRecordColumns.Count) { return $false }
    for ($i = 0; $i -lt $script:FailedRecordColumns.Count; $i++) {
        if ($FieldName[$i] -cne $script:FailedRecordColumns[$i]) { return $false }
    }
    $true
}

function Remove-ImportFailedRecordColumn {
    <#
    .SYNOPSIS
        Removes the fixed columns of a failed-records file from the field
        names and from every record, and gives a column the writer renamed
        to '<name> (source)' its original name back. Returns the field names.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes in-memory records only.')]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)] [string[]] $FieldName,
        [AllowEmptyCollection()] [object[]] $Record = @()
    )
    $renamed = [ordered]@{}
    foreach ($name in $FieldName) {
        if ($name -cin $script:FailedRecordColumns) { continue }
        $original = $name
        foreach ($column in $script:FailedRecordColumns) {
            if ($name -ceq "$column (source)") { $original = $column }
        }
        $renamed[$name] = $original
    }
    foreach ($item in $Record) {
        $fields = [ordered]@{}
        foreach ($name in @($item.Fields.Keys)) {
            if ($renamed.Contains($name)) { $fields[$renamed[$name]] = $item.Fields[$name] }
        }
        $item.Fields = $fields
    }
    [string[]] @($renamed.Values)
}
