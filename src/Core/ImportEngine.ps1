# The import engine (design D5): runs the stages in the specified order.
#
#   read -> schema discovery -> mapping -> conversion -> validation
#        -> write (only with -Execute, after confirmation) -> report
#
# Stage contract: every stage takes the run context (a hashtable) and stores
# its output in it. Records are buffered as one list, so every record is
# validated before the first write. Each record carries a Status property
# (Empty, Invalid, Valid, Unchanged, Created, Updated, Failed, Unknown) and
# its issues; validation also plans its write (Action Create/Update).
#
# Context keys:
#   Options     read-only options object (Core/Options.ps1)
#   Format      resolved source format (xlsx, csv, tsv, json, xml)
#   IsDryRun    $true unless -Execute was given and confirmed
#   SourceFields  source field names in source order (set by the read stage)
#   Records     list of records (set by the read stage; the conversion stage sets
#               each record's Values, validation its Status, the write stage
#               Created/Failed/Unknown and ItemId)
#   ReadStatistic  read / empty / with issues / candidates (set by the read stage)
#   Connection  PnP connection (set by the schema discovery stage)
#   AuthenticationMethod  how the connection was obtained (name only, never secrets)
#   Schema      target list schema: List, Fields (descriptors), TimeZone,
#               CanAddItems, CanEditItems ($null in write mode insert)
#               (set by the schema discovery stage)
#   Mapping     Rows, Issues, HasErrors (set by the mapping stage)
#   UserAdditions  users added to the site during a real import, before the
#               first write (field-resolvers; Complete-ImportUserResolution)
#   Output      run output: counts, mapping, records with converted values and
#               issues (Reporting/RunOutput.ps1), for the report stage
#   FailedRecordsPath  failed-records CSV of a real import, or $null
#   UpdatesPath  updates CSV (old and new values) of a real import, or $null
#   RunId, RunStartedUtc  run identity (import-reporting D3); RunFiles: files
#               created for this run
#   RunStatus, AbortReason  Completed, or Aborted with the reason
#   Journal     open journal of a real import (import-reporting D2), or $null
#   ReportPath  path of the JSON report; ReportFiles: all report files
#   ReportRetention  { Runs; Files; WhatIf } removed by report retention, or $null
#   ManualMapping  manual mappings incl. interactive answers (set by the mapping
#               stage); MappingSuggestions: unresolved fields' suggestions
#   ResumeReport  the earlier report of a resume, or $null; Resume: the record
#               selection of a resume (Core/Resume.ps1), set after reading

$script:RecordStatuses = @('Empty', 'Invalid', 'Valid', 'Unchanged', 'Created', 'Updated', 'Failed', 'Unknown')

function Invoke-ImportEngine {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'Calls ShouldProcess on the calling cmdlet (Import-SPListData), once the number of items to create is known.')]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Options,

        # The calling cmdlet, for ShouldProcess on the real import.
        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet] $Cmdlet,

        # The earlier report of a resume (Core/Resume.ps1), or $null.
        [object] $ResumeReport
    )

    $context = @{
        Options    = $Options
        Format     = $null
        IsDryRun   = $true
        SourceFields = @()
        Records    = [System.Collections.Generic.List[object]]::new()
        ReadStatistic = $null
        Connection = $null
        AuthenticationMethod = $null
        Schema     = $null
        Mapping    = $null
        UserAdditions = [System.Collections.Generic.List[object]]::new()
        Output     = $null
        FailedRecordsPath = $null
        UpdatesPath = $null
        RunStartedUtc = [datetime]::UtcNow
        RunId      = $null
        RunFiles   = [System.Collections.Generic.List[string]]::new()
        RunStatus  = 'Completed'
        AbortReason = $null
        Journal    = $null
        ReportPath = $null
        ReportFiles = @()
        ReportRetention = $null
        ResumeReport = $ResumeReport
        Resume     = $null
        ManualMapping = $null
        MappingSuggestions = @()
    }
    Initialize-ImportRunIdentity -Context $context

    # Checks that need no SharePoint access come first.
    $context.Format = Assert-ImportSource -Options $Options
    Assert-ImportTargetSite -Options $Options
    if ($ResumeReport) { Assert-ImportResume -Options $Options -ResumeReport $ResumeReport }
    Assert-ImportWriteMode -Options $Options

    # A crashed earlier run may have left a journal: render its report first.
    try { Complete-ImportLeftoverJournal -Context $context }
    catch { Write-Warning "A journal of an earlier run could not be rendered: $($_.Exception.Message)" }

    # From here on every run writes a report, also when it aborts.
    try {
        Read-ImportSource -Context $context
        if ($ResumeReport) { Select-ImportResumeRecord -Context $context }
        $nothingLeft = $ResumeReport -and @($context.Records | Where-Object Status -NE 'Empty').Count -eq 0
        if ($nothingLeft) {
            Write-Information -MessageData "Nothing remains to import: run $($context.Resume.PreviousRunId) left no record to process." -Tags 'SPListImport', 'Resume'
        } else {
            Invoke-ImportPipeline -Context $context -Cmdlet $Cmdlet
        }

        # The dry run skips the write stage only; everything before it ran.
        $context.Output = New-ImportRunOutput -Context $context
        if ($context.IsDryRun) {
            Write-ImportRunSummary -Output $context.Output -IncludeValues:([bool] $Options.run.includeValuesInReport)
        }
    } catch {
        $context.RunStatus = 'Aborted'
        $context.AbortReason = $_.Exception.Message
        try {
            $context.ReportPath = Write-ImportReport -Context $context -Cmdlet $Cmdlet
        } catch {
            Write-Warning "The report of the aborted run $($context.RunId) could not be written: $($_.Exception.Message)"
        } finally {
            Stop-ImportJournal -Context $context
        }
        throw
    }

    $context.ReportPath = Write-ImportReport -Context $context -Cmdlet $Cmdlet

    New-ImportResult -Context $context
}

function Invoke-ImportPipeline {
    # Stages 2 to 6, after reading: schema discovery, mapping, conversion,
    # validation and, with -Execute and confirmation, the write stage.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'Calls ShouldProcess on the calling cmdlet (Import-SPListData), once the number of items to create is known.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [System.Management.Automation.PSCmdlet] $Cmdlet
    )
    $options = $Context.Options
    $Context.Connection = Connect-ImportTarget -Context $Context
    Get-ImportTargetSchema -Context $Context
    Invoke-ImportMapping -Context $Context
    if ($options.run.saveProfile) { $null = Save-ImportProfile -Context $Context -Cmdlet $Cmdlet }
    ConvertTo-ImportValue -Context $Context
    Test-ImportRecord -Context $Context
    # The preview is read-only and comes before any confirmation prompt.
    if ($options.run.preview) { Write-ImportPreview -Context $Context }

    # Dry run unless -Execute was given on the command line. Profiles cannot
    # set run.execute (Core/Options.ps1 never reads 'run' from a profile).
    if (-not $options.run.execute) { return }

    $valid = @($Context.Records | Where-Object Status -EQ 'Valid')
    $site = if ($options.connection.connection) { $options.connection.connection.Url } else { $options.siteUrl }
    $target = "list '$($options.listName)' at $site"
    # The prompt names the write mode and what it writes (import-safety).
    $mode = Get-ImportWriteMode -Options $options
    $action = if ($mode -eq 'insert') { "Create $($valid.Count) list item(s)" } else {
        $toCreate = @($valid | Where-Object Action -EQ 'Create').Count
        $toUpdate = @($valid | Where-Object Action -EQ 'Update').Count
        $unchanged = @($Context.Records | Where-Object Status -EQ 'Unchanged').Count
        "Write mode $($mode): create $toCreate list item(s) and update $toUpdate ($unchanged unchanged, not written)"
    }
    $resume = $Context['Resume']
    if ($resume) {
        $action += " (resuming run $($resume.PreviousRunId): $($resume.SkippedCreated) record(s) it created are skipped"
        if ($resume.IncludedUnknown -gt 0) {
            $action += "; $($resume.IncludedUnknown) record(s) with the earlier outcome Unknown are included because of -IncludeUnknown"
        }
        $action += ')'
    }
    # A re-run is never silent (import-safety D5): without duplicate
    # detection, an insert prompt states how many items the list already has.
    $existing = [int] (Get-ObjectPropertyValue (Get-ObjectPropertyValue $Context.Schema 'List') 'ItemCount')
    if ($mode -eq 'insert' -and $existing -gt 0 -and @($options.options.duplicateCheckFields).Count -eq 0) {
        $action += " (the list already has $existing item(s); duplicate detection is off, so they are not " +
            'compared with the source: see -DuplicateCheckFields)'
    }
    if ($Cmdlet.ShouldProcess($target, $action)) {
        $Context.IsDryRun = $false
        Complete-ImportUserResolution -Context $Context
        Start-ImportJournal -Context $Context
        Write-ImportRecord -Context $Context
        $Context.FailedRecordsPath = Write-ImportFailedRecord -Context $Context
        $Context.UpdatesPath = Write-ImportUpdatesFile -Context $Context
    }
}

function New-ImportResult {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    $result = [ordered]@{
        PSTypeName = 'SPListImport.ImportResult'
        RunId      = $Context['RunId']
        IsDryRun   = $Context.IsDryRun
        WriteMode  = Get-ImportWriteMode -Options $Context.Options
        Source     = $Context.Options.source.path
        Format     = $Context.Format
        SiteUrl    = if ($Context.Options.connection.connection) { $Context.Options.connection.connection.Url } else { $Context.Options.siteUrl }
        List       = $Context.Options.listName
        Total      = $Context.Records.Count
    }
    foreach ($status in $script:RecordStatuses) {
        $result[$status] = @($Context.Records | Where-Object Status -EQ $status).Count
    }
    $resume = $Context['Resume']
    if ($resume) { $result.Unknown += $resume.ExcludedUnknown.Count }
    $result.ResumedFrom = if ($resume) { $resume.PreviousRunId } else { $null }
    $result.ReportPath = $Context.ReportPath
    $result.ReportFiles = @($Context['ReportFiles'])
    $result.FailedRecordsPath = $Context.FailedRecordsPath
    $result.UpdatesPath = $Context['UpdatesPath']

    if ($Context.Options.run.includeDetails) {
        # add-import-result-details D1-D4: present only with -IncludeDetails.
        $details = Get-ImportResultDetail -Context $Context
        foreach ($key in $details.Keys) { $result[$key] = $details[$key] }
    }

    [pscustomobject] $result
}

function Get-ImportResultDetail {
    # Mapping (all rows, D2), mapping issues, writable target fields (D3) and
    # the run output's records (D4). Values are included regardless of
    # -IncludeValuesInReport (D5): this only reaches the caller's session.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $mapping = $Context.Mapping
    $schema = $Context.Schema
    $output = $Context.Output
    [ordered]@{
        Mapping       = @(if ($mapping) {
                foreach ($row in @($mapping.Rows)) {
                    [pscustomobject]@{
                        SourceField        = Get-ObjectPropertyValue $row 'SourceField'
                        TargetInternalName = Get-ObjectPropertyValue $row 'TargetInternalName'
                        TargetDisplayName  = Get-ObjectPropertyValue $row 'TargetDisplayName'
                        TargetType         = Get-ObjectPropertyValue $row 'TargetType'
                        Origin             = Get-ObjectPropertyValue $row 'Origin'
                    }
                }
            })
        MappingIssues = @(if ($mapping) { @($mapping.Issues) })
        TargetFields  = @(if ($schema) {
                foreach ($field in @($schema.Fields | Where-Object Writable)) {
                    [pscustomobject]@{
                        InternalName = $field.InternalName
                        DisplayName  = $field.DisplayName
                        Type         = $field.Type
                        Required     = [bool] $field.Required
                    }
                }
            })
        Records       = @(if ($output) { @($output.Records) })
    }
}
