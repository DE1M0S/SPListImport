# Failed-records file (import-execution, design D4): after an executing run
# with Failed or Unknown records, those records are written to a CSV file
# with their ORIGINAL source values, ready to correct and re-import.
#
# CSV, comma-separated, UTF-8 with BOM (Excel detects the encoding).
# Columns: Locator, Status, IssueCodes, IssueMessages, then one column per
# source field in source order. Lists are joined with multiValueDelimiter.
# The file contains user data by design: it is written only locally, next to
# the reports (git-ignored), and never logged.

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

function New-ImportReportFile {
    # Creates a new file (never overwrites): <prefix>-<yyyyMMdd-HHmmss>[-n].<extension>.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates a new report file next to the reports; never overwrites.')]
    param([Parameter(Mandatory)] [string] $Directory, [Parameter(Mandatory)] [string] $Prefix, [Parameter(Mandatory)] [string] $Extension)
    $null = New-Item -ItemType Directory -Path $Directory -Force
    $stamp = [datetime]::Now.ToString('yyyyMMdd-HHmmss', [cultureinfo]::InvariantCulture)
    for ($n = 1; $n -lt 1000; $n++) {
        $suffix = if ($n -eq 1) { '' } else { "-$n" }
        $path = Join-Path $Directory "$Prefix-$stamp$suffix.$Extension"
        try {
            $stream = [System.IO.File]::Open($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
            return [pscustomobject]@{ Path = (Resolve-Path -LiteralPath $path).ProviderPath; Stream = $stream }
        } catch [System.IO.IOException] {
            if (-not (Test-Path -LiteralPath $path)) { throw }
        }
    }
    throw "No free file name for $Prefix in $Directory."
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
            IssueCodes    = (@($record.Issues | ForEach-Object Code) -join '; ')
            IssueMessages = (@($record.Issues | ForEach-Object Message) -join ' | ')
        }
        foreach ($name in $sourceFields) {
            $value = if ($record.Fields.Contains($name)) { $record.Fields[$name] } else { $null }
            $row[$columnNames[$name]] = ConvertTo-ImportFailedRecordText -Value $value -Delimiter $delimiter
        }
        [pscustomobject] $row
    }
    $text = ($rows | ConvertTo-Csv -NoTypeInformation -UseQuotes AsNeeded) -join "`r`n"

    $directory = if ($options.run.reportDirectory) { $options.run.reportDirectory } else { './reports' }
    $file = New-ImportReportFile -Directory $directory -Prefix 'failed-records' -Extension 'csv'
    try {
        [byte[]] $bytes = [System.Text.UTF8Encoding]::new($true).GetPreamble() + [System.Text.Encoding]::UTF8.GetBytes($text + "`r`n")
        $file.Stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $file.Stream.Dispose()
    }
    Write-Information -MessageData "Failed records ($($records.Count)): $($file.Path)" -Tags 'SPListImport', 'Report'
    $file.Path
}
