# The import report (import-reporting, design D1-D7).
#
# One in-memory model, rendered into
#   <runId>.report.json   canonical, complete (schemas/import-report.schema.json)
#   <runId>.records.csv   one row per record entry
#   <runId>.issues.csv    one row per issue
#   <runId>.report.xlsx   Summary/Records/Issues, only with -XlsxReport
# (<runId>.failed.csv comes from the failed-records writer, FailedRecords.ps1;
# <runId>.updates.csv from the updates-file writer, UpdatesFile.ps1.)
#
# Privacy (D5): no source or converted values, unless the user opts in with
# -IncludeValuesInReport; then each issue that names a field carries that
# field's source value. No full record dumps. No secrets (options are an
# allowlist; the authentication method by name only).
#
# Crash safety (D2): a real import keeps <runId>.journal.jsonl: the first line
# is the report model as it stands before writing (status Aborted), each
# further line one write outcome. The journal is deleted once the final
# report is written; a journal left behind by a crashed run is rendered as
# an Aborted report by the next run.

$script:ReportVersion = 2   # 2: write modes (add-upsert); version 1 reports are still read
$script:ReportRecordColumns = @('RunId', 'Locator', 'Status', 'ItemId', 'ChangedFields', 'IssueCodes', 'FirstErrorMessage')
$script:ReportIssueColumns = @('RunId', 'Locator', 'Severity', 'Code', 'Field', 'Message')
$script:ReportStatuses = @('Invalid', 'Valid', 'Unchanged', 'Created', 'Updated', 'Failed', 'Unknown', 'NotProcessed')
$script:JournalAbortReason = 'The run ended before its report was written (the process stopped unexpectedly).'

function ConvertTo-ImportReportTime {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value)
    if ($null -eq $Value) { return $null }
    ([datetime] $Value).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [cultureinfo]::InvariantCulture)
}

function Copy-ImportReportData {
    # A JSON-ready copy: dictionaries -> ordered, lists -> arrays, scalars as is.
    # SecureStrings and other objects are dropped (never rendered).
    [CmdletBinding()]
    param([AllowNull()] $Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [string] -or $Value -is [decimal] -or $Value.GetType().IsPrimitive) { return $Value }
    if ($Value -is [datetime]) { return ConvertTo-ImportReportTime $Value }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $Value.Keys) { $copy["$key"] = Copy-ImportReportData $Value[$key] }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable]) { return , @(foreach ($item in $Value) { Copy-ImportReportData $item }) }
    $null
}

function Get-ImportReportOption {
    <#
    .SYNOPSIS
        The effective options for the report: an allowlist. Connection
        settings are never copied; only the authentication method name.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $options = $Context.Options
    $source = [ordered]@{}
    foreach ($key in 'format', 'worksheet', 'headerRow', 'delimiter', 'encoding', 'recordPath') {
        $source[$key] = Copy-ImportReportData (Get-ObjectPropertyValue $options.source $key)
    }
    $mapping = [ordered]@{}
    # Manual mappings as applied, including interactive answers (mapping-assistance).
    $configured = if ($Context['ManualMapping']) { $Context.ManualMapping } else { Get-ObjectPropertyValue $options 'mapping' }
    if ($configured -is [System.Collections.IDictionary]) {
        foreach ($key in $configured.Keys) {
            $target = $configured[$key]
            $mapping["$key"] = if ($null -eq $target) { $null } else { "$target" }
        }
    }
    $settings = [ordered]@{}
    foreach ($key in 'culture', 'multiValueDelimiter', 'dateFormats', 'batchSize', 'continueOnError', 'lookupKeyFields', 'duplicateCheckFields', 'writeMode', 'keyFields', 'suggestionThreshold', 'resolveUserDisplayNames', 'sharePointExportValues', 'reportRetentionDays', 'reportRetentionRuns') {
        $settings[$key] = Copy-ImportReportData (Get-ObjectPropertyValue $options.options $key)
    }
    $run = [ordered]@{}
    foreach ($key in 'execute', 'reportDirectory', 'xlsxReport', 'includeValuesInReport') {
        $run[$key] = Copy-ImportReportData (Get-ObjectPropertyValue $options.run $key)
    }
    [ordered]@{
        authenticationMethod = if ($Context['AuthenticationMethod']) { "$($Context.AuthenticationMethod)" } else { $null }
        source               = $source
        mapping              = $mapping
        options              = $settings
        run                  = $run
    }
}

function Get-ImportReportSourceValue {
    # The source value of an issue's field (values opt-in only): the source
    # column itself, or the column mapped to the target field, else the value
    # the issue recorded.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] $Record, [Parameter(Mandatory)] $Issue)
    $delimiter = Get-ObjectPropertyValue $Context.Options.options 'multiValueDelimiter'
    if (-not $delimiter) { $delimiter = ';' }
    $field = $Issue.Field
    $fields = $Record.Fields
    if ($fields -and $fields.Contains($field)) { return ConvertTo-ImportFailedRecordText -Value $fields[$field] -Delimiter $delimiter }
    $rows = @(Get-ObjectPropertyValue $Context['Mapping'] 'Rows')
    $row = $rows | Where-Object { $_ -and $_.TargetInternalName -eq $field } | Select-Object -First 1
    if ($row -and $fields -and $fields.Contains($row.SourceField)) {
        return ConvertTo-ImportFailedRecordText -Value $fields[$row.SourceField] -Delimiter $delimiter
    }
    $value = Get-ObjectPropertyValue $Issue 'Value'
    if ($null -eq $value) { return $null }
    ConvertTo-ImportFailedRecordText -Value $value -Delimiter $delimiter
}

function ConvertTo-ImportReportIssue {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] $Record, [Parameter(Mandatory)] $Issue)
    $entry = [ordered]@{
        severity = "$($Issue.Severity)"
        code     = "$($Issue.Code)"
        field    = if ($Issue.Field) { "$($Issue.Field)" } else { $null }
        message  = "$($Issue.Message)"
    }
    if ($Context.Options.run.includeValuesInReport -and $Issue.Field) {
        $entry.sourceValue = Get-ImportReportSourceValue -Context $Context -Record $Record -Issue $Issue
    }
    $entry
}

function ConvertTo-ImportReportRecord {
    # One report entry. A record without a final status for its mode was not
    # processed: no status yet (aborted run), or still Valid after a real import.
    # The planned action and the matched item ID come from validation
    # (item-update); changed fields are names only, never values.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] $Record)
    $status = $Record.Status
    if (-not $status -or (-not $Context.IsDryRun -and $status -eq 'Valid')) { $status = 'NotProcessed' }
    $itemId = Get-ObjectPropertyValue $Record 'ItemId'
    $action = Get-ObjectPropertyValue $Record 'Action'
    if ($status -in 'Invalid', 'Unchanged' -or $action -notin 'Create', 'Update') { $action = $null }
    $keepId = $status -in 'Created', 'Updated', 'Unchanged' -or $action -eq 'Update'
    $changed = if ($status -ne 'Unchanged') { @(Get-ObjectPropertyValue $Record 'Changes' | Where-Object { $null -ne $_ } | ForEach-Object { "$($_.Field)" }) } else { @() }
    [ordered]@{
        locator       = [ordered]@{ display = "$($Record.Locator.Display)"; parts = Copy-ImportReportData $Record.Locator.Parts }
        status        = $status
        action        = $action
        itemId        = if ($keepId -and $null -ne $itemId) { [int] $itemId } else { $null }
        changedFields = @($changed)
        issues        = @(foreach ($issue in $Record.Issues) { ConvertTo-ImportReportIssue -Context $Context -Record $Record -Issue $issue })
    }
}

function Update-ImportReportCount {
    # Recomputes counts and notes from the record entries.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes the in-memory report model only.')]
    param([Parameter(Mandatory)] $Model)
    $counts = $Model.counts
    foreach ($status in $script:ReportStatuses) {
        $key = $status.Substring(0, 1).ToLowerInvariant() + $status.Substring(1)
        $counts[$key] = @($Model.records | Where-Object { $_.status -eq $status }).Count
    }
    $counts.read = $counts.empty + ($script:ReportStatuses | ForEach-Object {
            $counts[$_.Substring(0, 1).ToLowerInvariant() + $_.Substring(1)] } | Measure-Object -Sum).Sum

    $notes = [System.Collections.Generic.List[string]]::new()
    if ($Model.run.mode -eq 'DryRun') { $notes.Add('Dry run: nothing was written to the list.') }
    $source = $Model['source']
    if ($source -is [System.Collections.IDictionary] -and $source.Contains('skippedNested')) {
        foreach ($entry in @($source['skippedNested'])) {
            $notes.Add("'$($entry.name)' in the source was not imported: it holds nested content in $($entry.records) record(s).")
        }
    }
    if ($Model.Contains('mappingSuggestions')) {
        foreach ($suggestion in @($Model['mappingSuggestions'])) {
            $targets = (@($suggestion.suggestions) | ForEach-Object { "'$($_.displayName)' ($($_.internalName))" }) -join ', '
            $notes.Add("Mapping suggestion (not applied) for the unmapped source field '$($suggestion.sourceField)': $targets.")
        }
    }
    $resume = if ($Model.Contains('resume')) { $Model['resume'] } else { $null }
    if ($resume) {
        $notes.Add("Resumed from run $($resume.previousRunId): $($resume.skippedCreated) record(s) created by that run were skipped.")
        if ($resume['skippedUpdated'] -gt 0) {
            $notes.Add("$($resume['skippedUpdated']) record(s) that run updated or found unchanged were skipped.")
        }
        if ($resume.selected -eq 0) { $notes.Add('Nothing remains to import.') }
        if ($resume.excludedUnknown -gt 0) {
            $notes.Add("$($resume.excludedUnknown) record(s) were excluded pending verification (Unknown in run $($resume.previousRunId)): " +
                'check the list, then resume with -IncludeUnknown if their items do not exist.')
        }
        if ($resume.includedUnknown -gt 0) {
            $notes.Add("$($resume.includedUnknown) record(s) with the earlier outcome Unknown were included (-IncludeUnknown).")
        }
    }
    if ($counts.unknown -gt 0) {
        $notes.Add("$($counts.unknown) record(s) have the status Unknown: their items may or may not exist in the list. " +
            'Check the list for them before any retry; they were not retried.')
    }
    $byName = if ($Model.Contains('displayNameMatches')) { $Model['displayNameMatches'] } else { $null }
    if ($byName) {
        $notes.Add("$($byName.values) person value(s) were matched by display name ($($byName.distinctNames) distinct name(s)); check them before a real import.")
    }
    $added = @($Model['usersAdded']).Where({ $null -ne $_ }).Count
    if ($added -gt 0) {
        $notes.Add("$added user(s) were added to the site's user list because person fields refer to them (see usersAdded).")
    }
    if ($Model.run.status -eq 'Aborted') {
        $notes.Add("The run aborted: $($counts.notProcessed) record(s) were not processed.")
    }
    $Model.notes = @($notes)
}

function New-ImportReportModel {
    <#
    .SYNOPSIS
        Builds the report model of the run from the context.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [ValidateSet('Completed', 'Aborted')] [string] $Status = 'Completed',
        [string] $AbortReason
    )
    Initialize-ImportRunIdentity -Context $Context
    $options = $Context.Options
    $path = Get-ObjectPropertyValue $options.source 'path'
    $fullPath = if ($path) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path) } else { '' }
    $hash = $null
    if ($fullPath -and (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        try { $hash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToLowerInvariant() } catch { $hash = $null }
    }
    $connection = Get-ObjectPropertyValue $options.connection 'connection'
    $siteUrl = if ($connection) { "$(Get-ObjectPropertyValue $connection 'Url')" } else { $options.siteUrl }

    $empty = @($Context.Records | Where-Object { $_.Status -eq 'Empty' }).Count
    $model = [ordered]@{
        reportVersion = $script:ReportVersion
        run           = [ordered]@{
            id          = $Context.RunId
            mode        = if ($Context.IsDryRun) { 'DryRun' } else { 'Execute' }
            status      = $Status
            abortReason = if ($Status -eq 'Aborted') { if ($AbortReason) { $AbortReason } else { 'Unknown reason.' } } else { $null }
            startedUtc  = ConvertTo-ImportReportTime $Context.RunStartedUtc
            endedUtc    = ConvertTo-ImportReportTime ([datetime]::UtcNow)
            toolVersion = "$($ExecutionContext.SessionState.Module.Version)"
        }
        source        = [ordered]@{
            fileName = if ($fullPath) { [System.IO.Path]::GetFileName($fullPath) } else { '' }
            path     = $fullPath
            sha256   = $hash
            format   = if ($Context['Format']) { "$($Context.Format)" } else { $null }
        }
        target        = [ordered]@{ siteUrl = $siteUrl; list = $options.listName }
        options       = Get-ImportReportOption -Context $Context
        counts        = [ordered]@{ read = 0; empty = $empty; invalid = 0; valid = 0; created = 0; failed = 0; unknown = 0; notProcessed = 0; unchanged = 0; updated = 0 }
        # Users SharePoint added to the site's user list for person fields
        # (import-safety D6: the one change outside list items; real imports only).
        usersAdded    = @(foreach ($user in @($Context['UserAdditions'])) {
                if ($null -eq $user) { continue }
                $id = Get-ObjectPropertyValue $user 'Id'
                [ordered]@{ loginName = "$(Get-ObjectPropertyValue $user 'LoginName')"; id = if ($null -ne $id) { [int] $id } else { $null } }
            })
        notes         = @()
        records       = [System.Collections.Generic.List[object]]::new()
    }
    foreach ($record in $Context.Records) {
        if ($record.Status -eq 'Empty') { continue }
        $model.records.Add((ConvertTo-ImportReportRecord -Context $Context -Record $record))
    }
    # Hierarchical sources: properties skipped as nested content (json-source).
    $skippedNested = @(Get-ObjectPropertyValue $Context['ReadStatistic'] 'SkippedNested' | Where-Object { $null -ne $_ })
    if ($skippedNested.Count -gt 0) {
        $model.source.skippedNested = @(foreach ($entry in $skippedNested) { [ordered]@{ name = "$($entry.Name)"; records = [int] $entry.Records } })
    }
    # A resume (import-resume, D7): the earlier run, what was skipped, and the
    # Unknown records excluded pending verification (after the processed
    # records, so journal positions stay valid).
    $optional = [ordered]@{}
    $suggestions = @($Context['MappingSuggestions'] | Where-Object { $null -ne $_ })
    if ($suggestions.Count -gt 0) {
        $optional.mappingSuggestions = @(foreach ($suggestion in $suggestions) {
                [ordered]@{
                    sourceField = "$($suggestion.SourceField)"
                    suggestions = @(foreach ($target in $suggestion.Suggestions) {
                            [ordered]@{ internalName = "$($target.InternalName)"; displayName = "$($target.DisplayName)"; score = [double] $target.Score }
                        })
                }
            })
    }
    # Person values matched by display name (user-display-name-resolution D5): counts only, no names.
    $displayNameMatches = $Context['DisplayNameMatches']
    if ($displayNameMatches -and [int] $displayNameMatches.Values -gt 0) {
        $optional.displayNameMatches = [ordered]@{ values = [int] $displayNameMatches.Values; distinctNames = [int] $displayNameMatches.DistinctNames }
    }
    $resume = $Context['Resume']
    if ($resume) {
        foreach ($record in $resume.ExcludedUnknown) {
            $model.records.Add((ConvertTo-ImportReportRecord -Context $Context -Record $record))
        }
        $optional.resume = [ordered]@{
            previousRunId    = "$($resume.PreviousRunId)"
            previousReport   = "$($resume.PreviousReport)"
            selected         = [int] $resume.Selected
            skippedCreated   = [int] $resume.SkippedCreated
            skippedUpdated   = [int] (Get-ObjectPropertyValue $resume 'SkippedUpdated')
            skippedNotListed = [int] $resume.SkippedNotListed
            includedUnknown  = [int] $resume.IncludedUnknown
            excludedUnknown  = [int] $resume.ExcludedUnknown.Count
        }
    }
    if ($optional.Count -gt 0) {
        # Optional sections go before notes.
        $ordered = [ordered]@{}
        foreach ($key in $model.Keys) {
            if ($key -eq 'notes') { foreach ($name in $optional.Keys) { $ordered[$name] = $optional[$name] } }
            $ordered[$key] = $model[$key]
        }
        $model = $ordered
    }
    Update-ImportReportCount -Model $model
    $model
}

function ConvertTo-ImportReportJson {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Model, [switch] $Compress)
    ConvertTo-Json -InputObject $Model -Depth 20 -Compress:$Compress
}

function ConvertFrom-ImportReportJson {
    # Parses report JSON into the model's shape (ordered dictionaries, arrays).
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Json)
    $model = ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 50
    $records = [System.Collections.Generic.List[object]]::new()
    foreach ($record in @($model.records)) { if ($null -ne $record) { $records.Add($record) } }
    $model.records = $records
    $model
}

function Get-ImportReportRow {
    # Rows for the records and issues CSV/XLSX projections.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Model)
    $runId = $Model.run.id
    $withValues = [bool] $Model.options.run.includeValuesInReport
    $recordRows = foreach ($record in $Model.records) {
        $errors = @($record.issues | Where-Object { $_.severity -eq 'Error' })
        [pscustomobject][ordered]@{
            RunId             = $runId
            Locator           = $record.locator.display
            Status            = $record.status
            ItemId            = if ($null -ne $record.itemId) { "$($record.itemId)" } else { '' }
            ChangedFields     = (@($record['changedFields']) | Where-Object { $_ }) -join ';'
            IssueCodes        = (@($record.issues | ForEach-Object { $_.code }) -join ';')
            FirstErrorMessage = if ($errors.Count -gt 0) { $errors[0].message } else { '' }
        }
    }
    $issueRows = foreach ($record in $Model.records) {
        foreach ($issue in $record.issues) {
            $row = [ordered]@{
                RunId    = $runId
                Locator  = $record.locator.display
                Severity = $issue.severity
                Code     = $issue.code
                Field    = "$($issue.field)"
                Message  = $issue.message
            }
            if ($withValues) { $row.SourceValue = "$($issue['sourceValue'])" }
            [pscustomobject] $row
        }
    }
    $issueColumns = if ($withValues) { @($script:ReportIssueColumns + 'SourceValue') } else { $script:ReportIssueColumns }
    [pscustomobject]@{ Records = @($recordRows); Issues = @($issueRows); IssueColumns = $issueColumns }
}

function Write-ImportXlsxReport {
    # Summary/Records/Issues workbook (EPPlus via ImportExcel): header rows,
    # filters, fixed column widths (no autosize: it needs libgdiplus on Linux).
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] $Model, $Rows, [string] $RunId)
    $summary = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in @(
            @('Run ID', $Model.run.id), @('Mode', $Model.run.mode), @('Status', $Model.run.status),
            @('Abort reason', $Model.run.abortReason), @('Started (UTC)', $Model.run.startedUtc), @('Ended (UTC)', $Model.run.endedUtc),
            @('Tool version', $Model.run.toolVersion), @('Source file', $Model.source.fileName), @('Source SHA-256', $Model.source.sha256),
            @('Source format', $Model.source.format), @('Site URL', $Model.target.siteUrl), @('List', $Model.target.list),
            @('Write mode', $(if ($Model.options.options['writeMode']) { $Model.options.options['writeMode'] } else { 'insert' })),
            @('Authentication method', $Model.options.authenticationMethod))) {
        $summary.Add(@($pair[0], "$($pair[1])"))
    }
    foreach ($key in 'read', 'empty', 'invalid', 'valid', 'unchanged', 'created', 'updated', 'failed', 'unknown', 'notProcessed') {
        $summary.Add(@("Count: $key", [int] $Model.counts[$key]))
    }
    foreach ($note in $Model.notes) { $summary.Add(@('Note', $note)) }

    $package = [OfficeOpenXml.ExcelPackage]::new()
    try {
        $sheets = @(
            @{ Name = 'Summary'; Columns = @('Item', 'Value'); Widths = @(28, 100); Rows = @($summary | ForEach-Object { , $_ }) }
            @{ Name = 'Records'; Columns = $script:ReportRecordColumns; Widths = @(24, 40, 14, 10, 30, 40, 80)
                Rows = @($Rows.Records | ForEach-Object { $r = $_; , @($script:ReportRecordColumns | ForEach-Object { $r.$_ }) }) }
            @{ Name = 'Issues'; Columns = $Rows.IssueColumns; Widths = @(24, 40, 10, 30, 24, 80, 40)
                Rows = @($Rows.Issues | ForEach-Object { $r = $_; , @($Rows.IssueColumns | ForEach-Object { $r.$_ }) }) }
        )
        foreach ($spec in $sheets) {
            $sheet = $package.Workbook.Worksheets.Add($spec.Name)
            for ($c = 0; $c -lt $spec.Columns.Count; $c++) {
                $cell = $sheet.Cells[[OfficeOpenXml.ExcelCellBase]::GetAddress(1, $c + 1)]
                $cell.Value = $spec.Columns[$c]
                $cell.Style.Font.Bold = $true
                $sheet.Column($c + 1).Width = $spec.Widths[[Math]::Min($c, $spec.Widths.Count - 1)]
            }
            $rowIndex = 2
            foreach ($row in $spec.Rows) {
                for ($c = 0; $c -lt $spec.Columns.Count; $c++) {
                    $sheet.Cells[[OfficeOpenXml.ExcelCellBase]::GetAddress($rowIndex, $c + 1)].Value = $row[$c]
                }
                $rowIndex++
            }
            $sheet.Cells[[OfficeOpenXml.ExcelCellBase]::GetAddress(1, 1, [Math]::Max(1, $rowIndex - 1), $spec.Columns.Count)].AutoFilter = $true
            $sheet.View.FreezePanes(2, 1)
        }
        $file = New-ImportRunFile -Context $Context -Kind 'report.xlsx' -RunId $RunId
        try { $package.SaveAs($file.Stream) } finally { $file.Stream.Dispose() }
        $file.Path
    } finally {
        $package.Dispose()
    }
}

function Write-ImportReportFile {
    <#
    .SYNOPSIS
        Renders a report model into its files (JSON, records/issues CSV, and
        XLSX if requested). Returns the paths, JSON first.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] $Model,
        # Set when rendering another run's report (a leftover journal).
        [string] $RunId
    )
    $json = New-ImportRunFile -Context $Context -Kind 'report.json' -RunId $RunId
    if (-not $RunId -and $Model.run.id -ne $Context.RunId) {
        # The first file of the run got a new run ID: the model follows.
        $Model.run.id = $Context.RunId
    }
    Write-ImportFileText -File $json -Text ((ConvertTo-ImportReportJson -Model $Model) + "`n")
    $rows = Get-ImportReportRow -Model $Model
    $paths = [System.Collections.Generic.List[string]]::new()
    $paths.Add($json.Path)
    $paths.Add((Write-ImportCsvFile -Context $Context -Kind 'records.csv' -Columns $script:ReportRecordColumns -Rows $rows.Records -RunId $RunId))
    $paths.Add((Write-ImportCsvFile -Context $Context -Kind 'issues.csv' -Columns $rows.IssueColumns -Rows $rows.Issues -RunId $RunId))
    if ($Model.options.run.xlsxReport) {
        $paths.Add((Write-ImportXlsxReport -Context $Context -Model $Model -Rows $rows -RunId $RunId))
    }
    , $paths.ToArray()
}

# --- Journal (D2) -------------------------------------------------------------

function Start-ImportJournal {
    <#
    .SYNOPSIS
        Opens the run's journal before the first write of a real import and
        writes the current report model (status Aborted) as its first line.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates the run journal next to the reports; never overwrites.')]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $model = New-ImportReportModel -Context $Context -Status Aborted -AbortReason $script:JournalAbortReason
    # Other processes may read it, but cannot open it exclusively while this run lives.
    $file = New-ImportRunFile -Context $Context -Kind 'journal.jsonl' -Share Read
    $model.run.id = $Context.RunId
    $writer = [System.IO.StreamWriter]::new($file.Stream, [System.Text.UTF8Encoding]::new($false))
    $writer.NewLine = "`n"
    $writer.WriteLine((ConvertTo-ImportReportJson -Model $model -Compress))
    $writer.Flush(); $file.Stream.Flush($true)

    $index = [System.Collections.Generic.Dictionary[object, int]]::new([System.Collections.Generic.ReferenceEqualityComparer]::Instance)
    $position = 0
    foreach ($record in $Context.Records) {
        if ($record.Status -eq 'Empty') { continue }
        $index[$record] = $position
        $position++
    }
    $Context.Journal = [pscustomobject]@{ Path = $file.Path; Stream = $file.Stream; Writer = $writer; Index = $index }
}

function Add-ImportJournalOutcome {
    # Appends the outcomes of written records to the journal (flushed to disk).
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [AllowEmptyCollection()] [object[]] $Records = @())
    $journal = $Context['Journal']
    if (-not $journal) { return }
    foreach ($record in $Records) {
        $position = 0
        if (-not $journal.Index.TryGetValue($record, [ref] $position)) { continue }
        $entry = ConvertTo-ImportReportRecord -Context $Context -Record $record
        $line = [ordered]@{ i = $position; status = $entry.status; action = $entry.action; itemId = $entry.itemId; changedFields = $entry.changedFields; issues = $entry.issues }
        $journal.Writer.WriteLine((ConvertTo-Json -InputObject $line -Depth 10 -Compress))
    }
    $journal.Writer.Flush(); $journal.Stream.Flush($true)
}

function Stop-ImportJournal {
    # Closes the journal; deletes it after the final report was written.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Closes and removes the run journal only.')]
    param([Parameter(Mandatory)] [hashtable] $Context, [switch] $Delete)
    $journal = $Context['Journal']
    if (-not $journal) { return }
    $Context.Journal = $null
    try { $journal.Writer.Dispose() } catch { Write-Verbose "Closing the journal: $($_.Exception.Message)" }
    if ($Delete) { Remove-Item -LiteralPath $journal.Path -Force -WhatIf:$false -Confirm:$false }
}

function Read-ImportJournal {
    <#
    .SYNOPSIS
        Rebuilds the report model of a run from its journal: the first line,
        then the outcome lines in order. A torn last line is ignored.
    #>
    [CmdletBinding()]
    param(
        # The journal, opened for reading (the caller holds it exclusively).
        [Parameter(Mandatory)] [System.IO.Stream] $Stream,
        [Parameter(Mandatory)] [datetime] $LastWriteUtc
    )
    $reader = [System.IO.StreamReader]::new($Stream, [System.Text.Encoding]::UTF8, $true, 4096, $true)
    try { $lines = @($reader.ReadToEnd() -split "`r?`n" | Where-Object { $_ }) } finally { $reader.Dispose() }
    if ($lines.Count -eq 0) { return $null }
    $model = ConvertFrom-ImportReportJson -Json $lines[0]
    for ($n = 1; $n -lt $lines.Count; $n++) {
        try { $line = ConvertFrom-Json -InputObject $lines[$n] -AsHashtable } catch { Write-Verbose "Journal line $($n + 1) is incomplete; ignored."; continue }
        $entry = $model.records[[int] $line.i]
        $entry.status = $line.status
        if ($line.Contains('action')) { $entry.action = $line.action }
        $entry.itemId = $line.itemId
        if ($line.Contains('changedFields')) { $entry.changedFields = @($line.changedFields) }
        $entry.issues = @($line.issues)
    }
    $model.run.status = 'Aborted'
    if (-not $model.run.abortReason) { $model.run.abortReason = $script:JournalAbortReason }
    $model.run.endedUtc = ConvertTo-ImportReportTime $LastWriteUtc
    Update-ImportReportCount -Model $model
    $model
}

function Complete-ImportLeftoverJournal {
    <#
    .SYNOPSIS
        Renders an Aborted report from every journal a crashed run left in
        the report directory, then deletes the journal. Journals still open
        in a running import are skipped.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Writes the missing report of an earlier run and removes its journal.')]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $directory = Get-ObjectPropertyValue $Context.Options.run 'reportDirectory'
    if (-not $directory) { $directory = './reports' }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($directory)
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return }

    foreach ($journal in @(Get-ChildItem -LiteralPath $full -Filter '*.journal.jsonl' -File)) {
        $runId = $journal.Name -replace '\.journal\.jsonl$', ''
        if ($Context['Journal'] -and $Context.Journal.Path -eq $journal.FullName) { continue }
        try {
            $lock = [System.IO.File]::Open($journal.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None)
        } catch [System.IO.IOException] {
            continue   # another import is still writing it
        }
        try {
            if (Test-Path -LiteralPath (Join-Path $full "$runId.report.json")) {
                $paths = @()   # the report was written; only the journal remained
            } else {
                $model = Read-ImportJournal -Stream $lock -LastWriteUtc $journal.LastWriteTimeUtc
                $paths = if ($model) { Write-ImportReportFile -Context $Context -Model $model -RunId $runId } else { @() }
            }
        } finally {
            $lock.Dispose()
        }
        Remove-Item -LiteralPath $journal.FullName -Force -WhatIf:$false -Confirm:$false
        foreach ($path in $paths) {
            Write-Information -MessageData "Report of the aborted run $($runId): $path" -Tags 'SPListImport', 'Report'
        }
        if (@($paths).Count -gt 0) {
            Write-Warning "The run $runId ended without its report; an Aborted report was written from its journal: $($paths[0])"
        }
    }
}
