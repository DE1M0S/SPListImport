# Read stage of the engine (stage 1).
#
# Assert-ImportSource runs before anything else touches the source or
# SharePoint (import-command: "Early failure before connecting").

function Assert-ImportSource {
    <#
    .SYNOPSIS
        Checks that the source exists and its format is supported. Returns the format.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Options
    )

    $path = $Options.source.path
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        throw (New-ImportError -Name 'SourceNotFound' -Category ObjectNotFound -TargetObject $path `
                -Message "The source file '$path' was not found.")
    }

    Resolve-ImportSourceFormat -Path $resolved -Format $Options.source.format
}

function Read-ImportSource {
    <#
    .SYNOPSIS
        Stage 1: reads the field names and all records through the source
        adapter, marks empty
        records (status Empty, never validated or written) and stores the read
        statistics in the context.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Context.Options.source.path)
    # Field names in source order, also for a file with a header and no records.
    $info = Get-ImportSourceInfo -Path $path -Format $Context.Format -Options $Context.Options.source
    $Context.SourceFields = @($info.FieldNames)
    $records = @(Read-ImportSourceRecord -Path $path -Format $Context.Format -Options $Context.Options.source)
    if (Test-ImportFailedRecordSource -FieldName $Context.SourceFields) {
        $Context.SourceFields = @(Remove-ImportFailedRecordColumn -FieldName $Context.SourceFields -Record $records)
        Write-Information -MessageData ("'{0}' is a failed-records file: its columns {1} are not imported." -f
            (Split-Path -Leaf $path), ($script:FailedRecordColumns -join ', ')) -Tags 'SPListImport', 'Read'
    }

    foreach ($record in $records) {
        if (Test-SourceRecordEmpty -Record $record) { $record.Status = 'Empty' }
        $Context.Records.Add($record)
    }

    $statistic = Get-SourceReadStatistic -Record $records
    # Hierarchical sources: properties skipped as nested content, each named
    # once with the number of records it occurred in (json-source).
    $skipped = @(Get-ObjectPropertyValue $info.Details 'skippedNested' | Where-Object { $null -ne $_ })
    $statistic | Add-Member -NotePropertyName SkippedNested -NotePropertyValue $skipped
    foreach ($entry in $skipped) {
        Write-Warning (("source-nested-skipped: The property '{0}' was skipped in {1} record(s): it holds nested content " +
                '(an object or an array of objects or arrays), and only values and lists of values are imported.') -f $entry.Name, $entry.Records)
    }
    $Context.ReadStatistic = $statistic
    Write-Information -MessageData ("Read {0} record(s) from '{1}': {2} empty, {3} with read issues, {4} candidate(s)." -f
        $statistic.Read, (Split-Path -Leaf $path), $statistic.Empty, $statistic.WithIssues, $statistic.Candidates)
}
