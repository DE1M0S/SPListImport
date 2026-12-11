# Import resume (import-resume, change add-import-resume).
#
# Import-SPListData -ResumeFrom <report> re-runs an earlier import from its
# JSON report:
#   Read-ImportResumeReport     reads and checks the earlier report (D1)
#   Get-ImportOption            puts the report's source and target below the
#                               profile and the command line (D7)
#   Assert-ImportResume         before reading or connecting: same source
#                               options, same target, unchanged source (D1, D4)
#   Select-ImportResumeRecord   after reading: keeps only the records the
#                               earlier report lists as not yet imported (D2, D3)
#
# A record is identified by its locator inside a source whose SHA-256 is
# unchanged. Created records are never selected; Unknown records only with
# -IncludeUnknown.

# Earlier statuses whose records a resume processes again (D2).
$script:ResumeSelectedStatuses = @('Invalid', 'Valid', 'NotProcessed', 'Failed')
$script:ResumeSourceOptionKeys = @('format', 'worksheet', 'headerRow', 'delimiter', 'encoding', 'recordPath')

function Read-ImportResumeReport {
    <#
    .SYNOPSIS
        Reads the JSON report of an earlier run for -ResumeFrom and checks
        that it holds what a resume needs.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Path)

    $fullPath = if ($Path) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path) } else { '' }
    if (-not $fullPath -or -not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw (New-ImportError -Name 'ResumeReportNotFound' -Category ObjectNotFound -TargetObject $Path `
                -Message "The report '$Path' given with -ResumeFrom was not found. Give the <runId>.report.json file of the earlier run.")
    }
    $invalid = "The file '$([System.IO.Path]::GetFileName($fullPath))' given with -ResumeFrom is not a usable SPListImport run report"
    try {
        $model = ConvertFrom-ImportReportJson -Json (Get-Content -LiteralPath $fullPath -Raw)
    } catch {
        throw (New-ImportError -Name 'ResumeReportInvalid' -Category InvalidData -TargetObject $Path `
                -Message "$invalid (it is not valid JSON). Give the <runId>.report.json file of the earlier run.")
    }

    $missing = [System.Collections.Generic.List[string]]::new()
    if ($model -isnot [System.Collections.IDictionary]) { $model = @{} }
    if ($model['reportVersion'] -ne $script:ReportVersion) { $missing.Add("reportVersion $script:ReportVersion") }
    foreach ($section in 'run', 'source', 'target', 'options') {
        if ($model[$section] -isnot [System.Collections.IDictionary]) { $missing.Add($section) }
    }
    if ($missing.Count -eq 0) {
        if (-not $model.run['id']) { $missing.Add('run.id') }
        if (-not $model.source['path']) { $missing.Add('source.path') }
        if (-not $model.source['sha256']) { $missing.Add('source.sha256') }
        if (-not $model.target['siteUrl']) { $missing.Add('target.siteUrl') }
        if (-not $model.target['list']) { $missing.Add('target.list') }
        if ($model.options['source'] -isnot [System.Collections.IDictionary]) { $missing.Add('options.source') }
    }
    foreach ($record in @($model['records'])) {
        if ($record -isnot [System.Collections.IDictionary] -or $record['locator'] -isnot [System.Collections.IDictionary] -or
            -not $record.locator['display'] -or -not $record['status']) {
            $missing.Add('records (each with locator and status)')
            break
        }
    }
    if ($missing.Count -gt 0) {
        throw (New-ImportError -Name 'ResumeReportInvalid' -Category InvalidData -TargetObject $Path `
                -Message "$invalid (missing: $($missing -join ', ')).")
    }

    [pscustomobject]@{
        PSTypeName = 'SPListImport.ResumeReport'
        Path       = $fullPath
        RunId      = "$($model.run.id)"
        Model      = $model
    }
}

function Get-ImportResumeOptionLayer {
    # The values a resume takes from the earlier report, as option paths:
    # defaults <- these <- profile <- command line (D7).
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)] $ResumeReport)
    $model = $ResumeReport.Model
    $layer = [ordered]@{
        'siteUrl'     = "$($model.target.siteUrl)"
        'listName'    = "$($model.target.list)"
        'source.path' = "$($model.source.path)"
    }
    foreach ($key in $script:ResumeSourceOptionKeys) {
        $layer["source.$key"] = $model.options.source[$key]
    }
    $layer
}

function Test-ImportResumeValueEqual {
    # Report values come from JSON (numbers as long); options from parameters.
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] $Expected, [AllowNull()] $Actual)
    if ($null -eq $Expected -or "$Expected" -eq '') { return ($null -eq $Actual -or "$Actual" -eq '') }
    if ($null -eq $Actual) { return $false }
    "$Expected" -ceq "$Actual"
}

function Get-ImportResumeFailedRecordPath {
    # The earlier run's failed-records file, if it is next to its report.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $ResumeReport)
    $path = Join-Path ([System.IO.Path]::GetDirectoryName($ResumeReport.Path)) "$($ResumeReport.RunId).failed.csv"
    if (Test-Path -LiteralPath $path -PathType Leaf) { $path } else { $null }
}

function Assert-ImportResume {
    <#
    .SYNOPSIS
        Checks, before the source is read and before connecting, that a
        resume reads the same records into the same list as the earlier run.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Options,
        [Parameter(Mandatory)] $ResumeReport
    )
    $model = $ResumeReport.Model
    $runId = $ResumeReport.RunId

    # D4: other source options would read other records under the same locators.
    $changed = foreach ($key in $script:ResumeSourceOptionKeys) {
        $expected = $model.options.source[$key]
        $actual = Get-ObjectPropertyValue $Options.source $key
        if (-not (Test-ImportResumeValueEqual -Expected $expected -Actual $actual)) {
            $was = if ($null -eq $expected -or "$expected" -eq '') { 'not set' } else { "'$expected'" }
            "$key (now '$actual', in run $runId $was)"
        }
    }
    if ($changed) {
        throw (New-ImportError -Name 'ResumeOptionNotAllowed' -Category InvalidArgument `
                -Message ("A resume reads the source with the options of run $($runId); these differ: " +
                    "$($changed -join '; '). Remove them from the command line or the profile."))
    }

    # Same site and list.
    $connection = Get-ObjectPropertyValue $Options.connection 'connection'
    $site = if ($connection) { "$(Get-ObjectPropertyValue $connection 'Url')" } else { "$($Options.siteUrl)" }
    $expectedSite = "$($model.target.siteUrl)"
    if ($site.TrimEnd('/') -ne $expectedSite.TrimEnd('/')) {
        throw (New-ImportError -Name 'ResumeTargetMismatch' -Category InvalidArgument `
                -Message "Run $runId imported into the site '$expectedSite', but this resume targets '$site'. A resume must use the same site and list.")
    }
    $list = "$($Options.listName)"
    $expectedList = "$($model.target.list)"
    if ($list -ne $expectedList) {
        throw (New-ImportError -Name 'ResumeTargetMismatch' -Category InvalidArgument `
                -Message "Run $runId imported into the list '$expectedList', but this resume targets the list '$list'. A resume must use the same site and list.")
    }

    # D1: locators identify the same records only in an unchanged file.
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Options.source.path)
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne "$($model.source.sha256)".ToLowerInvariant()) {
        $failed = Get-ImportResumeFailedRecordPath -ResumeReport $ResumeReport
        $hint = if ($failed) { "import its failed-records file instead: $failed" } else { "import the corrected records from that run's <runId>.failed.csv instead" }
        throw (New-ImportError -Name 'ResumeSourceChanged' -Category InvalidData -TargetObject $Options.source.path `
                -Message ("The source file '$([System.IO.Path]::GetFileName($path))' is not the file of run $runId (its content changed). " +
                    "A resume needs the unchanged file, because it finds the records by their position. To import corrected data, $hint"))
    }
}

function Get-ImportResumeLocatorKey {
    # A record's identity inside the source: its locator parts (worksheet,
    # row, ...), not the display text, which contains the file name.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Parts, [AllowNull()] $Display)
    if ($Parts -is [System.Collections.IDictionary] -and $Parts.Count -gt 0) {
        return (@(foreach ($key in @($Parts.Keys) | Sort-Object) { "$key=$([string]::Format([cultureinfo]::InvariantCulture, '{0}', $Parts[$key]))" }) -join ';')
    }
    "display=$Display"
}

function Select-ImportResumeRecord {
    <#
    .SYNOPSIS
        After the read stage of a resume: keeps only the records the earlier
        report lists as not imported yet (D2), handles Unknown records (D3)
        and records the selection in $Context.Resume.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $resumeReport = $Context.ResumeReport
    $includeUnknown = [bool] (Get-ObjectPropertyValue $Context.Options.run 'includeUnknown')
    $previous = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    foreach ($entry in @($resumeReport.Model['records'])) {
        $previous[(Get-ImportResumeLocatorKey -Parts $entry.locator['parts'] -Display $entry.locator.display)] = "$($entry.status)"
    }

    $selection = [pscustomobject]@{
        PreviousRunId       = $resumeReport.RunId
        PreviousReport      = $resumeReport.Path
        Selected            = 0
        SkippedCreated      = 0
        SkippedNotListed    = 0
        IncludedUnknown     = 0
        ExcludedUnknown     = [System.Collections.Generic.List[object]]::new()
    }
    $kept = [System.Collections.Generic.List[object]]::new()
    foreach ($record in $Context.Records) {
        if ($record.Status -eq 'Empty') { $kept.Add($record); continue }
        $status = $null
        $key = Get-ImportResumeLocatorKey -Parts $record.Locator.Parts -Display $record.Locator.Display
        if (-not $previous.TryGetValue($key, [ref] $status)) {
            $selection.SkippedNotListed++
        } elseif ($status -eq 'Created') {
            $selection.SkippedCreated++
        } elseif ($status -eq 'Unknown') {
            if ($includeUnknown) {
                $selection.IncludedUnknown++
                $selection.Selected++
                $kept.Add($record)
            } else {
                $record.Status = 'Unknown'
                Add-SourceRecordIssue -Record $record -Severity Warning -Code 'resume-unknown-excluded' `
                    -Message ("The outcome of this record in run $($resumeReport.RunId) is Unknown, so it was not retried. " +
                        'Check the list; if its item does not exist, resume again with -IncludeUnknown.')
                $selection.ExcludedUnknown.Add($record)
            }
        } elseif ($status -in $script:ResumeSelectedStatuses) {
            $selection.Selected++
            $kept.Add($record)
        } else {
            $selection.SkippedNotListed++
        }
    }
    $Context.Records = $kept
    $Context.Resume = $selection

    Write-Information -MessageData ("Resuming run {0}: {1} record(s) to process, {2} already created and skipped, {3} Unknown excluded, {4} Unknown included." -f
        $selection.PreviousRunId, $selection.Selected, $selection.SkippedCreated, $selection.ExcludedUnknown.Count, $selection.IncludedUnknown) -Tags 'SPListImport', 'Resume'
}
