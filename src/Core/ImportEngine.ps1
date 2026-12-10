# The import engine (design D5): runs the stages in the specified order.
#
#   read -> schema discovery -> mapping -> conversion -> validation
#        -> write (only with -Execute, after confirmation) -> report
#
# Stage contract: every stage takes the run context (a hashtable) and stores
# its output in it. Records are buffered as one list, so every record is
# validated before the first write. Each record carries a Status property
# (Empty, Invalid, Valid, Created, Failed, Unknown) and its issues.
#
# Context keys:
#   Options     read-only options object (Core/Options.ps1)
#   Format      resolved source format (xlsx, csv, tsv)
#   IsDryRun    $true unless -Execute was given and confirmed
#   SourceFields  source field names in source order (set by the read stage)
#   Records     list of records (set by the read stage; the conversion stage sets
#               each record's Values, validation its Status, the write stage
#               Created/Failed/Unknown and ItemId)
#   ReadStatistic  read / empty / with issues / candidates (set by the read stage)
#   Connection  PnP connection (set by the schema discovery stage)
#   AuthenticationMethod  how the connection was obtained (name only, never secrets)
#   Schema      target list schema: List, Fields (descriptors), TimeZone,
#               CanAddItems (set by the schema discovery stage)
#   Mapping     Rows, Issues, HasErrors (set by the mapping stage)
#   UserAdditions  users added to the site during a real import, before the
#               first write (field-resolvers; Complete-ImportUserResolution)
#   Output      run output: counts, mapping, records with converted values and
#               issues (Reporting/RunOutput.ps1), for the report stage
#   FailedRecordsPath  failed-records CSV of a real import, or $null
#   RunId, RunStartedUtc  run identity (import-reporting D3); RunFiles: files
#               created for this run
#   RunStatus, AbortReason  Completed, or Aborted with the reason
#   Journal     open journal of a real import (import-reporting D2), or $null
#   ReportPath  path of the JSON report; ReportFiles: all report files

$script:RecordStatuses = @('Empty', 'Invalid', 'Valid', 'Created', 'Failed', 'Unknown')

function Invoke-ImportEngine {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'Calls ShouldProcess on the calling cmdlet (Import-SPListData), once the number of items to create is known.')]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Options,

        # The calling cmdlet, for ShouldProcess on the real import.
        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet] $Cmdlet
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
        RunStartedUtc = [datetime]::UtcNow
        RunId      = $null
        RunFiles   = [System.Collections.Generic.List[string]]::new()
        RunStatus  = 'Completed'
        AbortReason = $null
        Journal    = $null
        ReportPath = $null
        ReportFiles = @()
    }
    Initialize-ImportRunIdentity -Context $context

    # Checks that need no SharePoint access come first.
    $context.Format = Assert-ImportSource -Options $Options
    Assert-ImportTargetSite -Options $Options

    # A crashed earlier run may have left a journal: render its report first.
    try { Complete-ImportLeftoverJournal -Context $context }
    catch { Write-Warning "A journal of an earlier run could not be rendered: $($_.Exception.Message)" }

    # From here on every run writes a report, also when it aborts.
    try {
        Read-ImportSource -Context $context
        $context.Connection = Connect-ImportTarget -Context $context
        Get-ImportTargetSchema -Context $context
        Invoke-ImportMapping -Context $context
        ConvertTo-ImportValue -Context $context
        Test-ImportRecord -Context $context

        # Dry run unless -Execute was given on the command line. Profiles cannot
        # set run.execute (Core/Options.ps1 never reads 'run' from a profile).
        if ($Options.run.execute) {
            $validCount = @($context.Records | Where-Object Status -EQ 'Valid').Count
            $site = if ($Options.connection.connection) { $Options.connection.connection.Url } else { $Options.siteUrl }
            $target = "list '$($Options.listName)' at $site"
            # A re-run is never silent (import-safety D5): without duplicate
            # detection, the prompt states how many items the list already has.
            $action = "Create $validCount list item(s)"
            $existing = [int] (Get-ObjectPropertyValue (Get-ObjectPropertyValue $context.Schema 'List') 'ItemCount')
            if ($existing -gt 0 -and @($Options.options.duplicateCheckFields).Count -eq 0) {
                $action += " (the list already has $existing item(s); duplicate detection is off, so they are not " +
                    'compared with the source: see -DuplicateCheckFields)'
            }
            if ($Cmdlet.ShouldProcess($target, $action)) {
                $context.IsDryRun = $false
                Complete-ImportUserResolution -Context $context
                Start-ImportJournal -Context $context
                Write-ImportRecord -Context $context
                $context.FailedRecordsPath = Write-ImportFailedRecord -Context $context
            }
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
            $context.ReportPath = Write-ImportReport -Context $context
        } catch {
            Write-Warning "The report of the aborted run $($context.RunId) could not be written: $($_.Exception.Message)"
        } finally {
            Stop-ImportJournal -Context $context
        }
        throw
    }

    $context.ReportPath = Write-ImportReport -Context $context

    New-ImportResult -Context $context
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
        Source     = $Context.Options.source.path
        Format     = $Context.Format
        SiteUrl    = if ($Context.Options.connection.connection) { $Context.Options.connection.connection.Url } else { $Context.Options.siteUrl }
        List       = $Context.Options.listName
        Total      = $Context.Records.Count
    }
    foreach ($status in $script:RecordStatuses) {
        $result[$status] = @($Context.Records | Where-Object Status -EQ $status).Count
    }
    $result.ReportPath = $Context.ReportPath
    $result.ReportFiles = @($Context['ReportFiles'])
    $result.FailedRecordsPath = $Context.FailedRecordsPath

    [pscustomobject] $result
}
