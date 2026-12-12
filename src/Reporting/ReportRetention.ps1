# Report retention (report-retention): opt-in removal of earlier runs' report
# files at the end of a run.
#
#   Get-ImportReportRun          finds the runs in the report directory (D1)
#   Select-ImportReportRetention picks the runs to remove (D2-D4)
#   Invoke-ImportReportRetention removes them, one ShouldProcess per run (D5),
#                                and writes the summary (D6)
#
# Only files named <runId>.<kind> directly in the report directory are ever
# touched. Never contacts SharePoint. Never throws: problems become warnings.

$script:ReportRunFilePattern = '^(?<id>\d{8}T\d{6}Z-[0-9a-fA-F]{4})\.(?<kind>[A-Za-z0-9.]+)$'

function Get-ImportReportRun {
    <#
    .SYNOPSIS
        Groups the run files directly in a directory by run ID. Returns
        { Id; StartedUtc; Files } per run; the start time comes from the ID.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Directory)

    $runs = [ordered]@{}
    foreach ($file in @(Get-ChildItem -LiteralPath $Directory -File -Force -ErrorAction Stop)) {
        $match = [regex]::Match($file.Name, $script:ReportRunFilePattern)
        if (-not $match.Success) { continue }
        $id = $match.Groups['id'].Value
        $started = [datetime]::MinValue
        $parsed = [datetime]::TryParseExact($id.Substring(0, 16), "yyyyMMdd'T'HHmmss'Z'", [cultureinfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal,
            [ref] $started)
        if (-not $parsed) { continue }   # e.g. month 13: not a run ID
        $key = $id.ToLowerInvariant()
        if (-not $runs.Contains($key)) {
            $runs[$key] = [pscustomobject]@{ Id = $id; StartedUtc = $started; Files = [System.Collections.Generic.List[string]]::new() }
        }
        $runs[$key].Files.Add($file.FullName)
    }
    @($runs.Values)
}

function Select-ImportReportRetention {
    <#
    .SYNOPSIS
        Returns the runs to remove. Age is measured from the current run's
        start (D2); keep-N orders by start time, then ID, and counts the
        protected runs as kept (D3, D4). Protected runs are never returned.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Run,
        [Parameter(Mandatory)] [string] $CurrentRunId,
        [Parameter(Mandatory)] [datetime] $CurrentStartedUtc,
        [AllowEmptyCollection()] [string[]] $ProtectedRunId = @(),
        [Nullable[int]] $MaximumAgeDays,
        [Nullable[int]] $KeepRuns
    )

    $protected = @(@($CurrentRunId) + @($ProtectedRunId) | Where-Object { $_ } | ForEach-Object { $_.ToLowerInvariant() })
    $selected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    if ($MaximumAgeDays) {
        $limit = [timespan]::FromDays([double] $MaximumAgeDays)
        foreach ($item in $Run) {
            if ($CurrentStartedUtc - $item.StartedUtc -gt $limit) { $null = $selected.Add($item.Id) }
        }
    }

    if ($KeepRuns) {
        # The current run always takes one place, even if it has no files yet
        # or a clock change makes an earlier run look newer (D3).
        $others = @($Run | Where-Object { $_.Id.ToLowerInvariant() -ne $CurrentRunId.ToLowerInvariant() } |
                Sort-Object -Property @{ Expression = 'StartedUtc'; Descending = $true }, @{ Expression = { $_.Id.ToLowerInvariant() }; Descending = $true })
        $places = $KeepRuns - 1
        foreach ($item in $others) {
            if ($places -gt 0) { $places--; continue }
            $null = $selected.Add($item.Id)
        }
    }

    @($Run | Where-Object { $selected.Contains($_.Id) -and $_.Id.ToLowerInvariant() -notin $protected } |
            Sort-Object -Property StartedUtc, Id)
}

function Test-ImportReportRemoval {
    # One ShouldProcess decision per run (D5). The real-import confirmation is
    # not reused: without an explicit -Confirm, removal does not prompt
    # (the cmdlet's ConfirmImpact would otherwise ask for every run), and
    # -WhatIf always lists instead of removing.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'Calls ShouldProcess on the calling cmdlet (Import-SPListData), once per run to remove.')]
    param(
        [AllowNull()] [System.Management.Automation.PSCmdlet] $Cmdlet,
        [Parameter(Mandatory)] [string] $Target,
        [Parameter(Mandatory)] [string] $Action
    )
    $confirmBound = $Cmdlet -and $Cmdlet.MyInvocation.BoundParameters.ContainsKey('Confirm')
    if ($Cmdlet -and ($WhatIfPreference -or $confirmBound)) { return $Cmdlet.ShouldProcess($Target, $Action) }
    if ($WhatIfPreference) {
        Write-Information -MessageData "What if: Performing the operation `"$Action`" on target `"$Target`"." -Tags 'SPListImport', 'ReportRetention' -InformationAction Continue
        return $false
    }
    $true
}

function Invoke-ImportReportRetention {
    <#
    .SYNOPSIS
        Removes the earlier runs that the retention options select, after the
        current run's report files are written. Returns
        { Runs; Files; WhatIf } or $null when no retention rule is set.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [System.Management.Automation.PSCmdlet] $Cmdlet
    )

    $settings = Get-ObjectPropertyValue $Context.Options 'options'
    $days = Get-ObjectPropertyValue $settings 'reportRetentionDays'
    $keep = Get-ObjectPropertyValue $settings 'reportRetentionRuns'
    if (-not $days -and -not $keep) { return $null }

    $whatIf = [bool] $WhatIfPreference
    $runsRemoved = 0
    $filesRemoved = 0
    try {
        $directory = Get-ImportReportDirectory -Context $Context
        $protected = @()
        $resumeReport = $Context['ResumeReport']
        if ($resumeReport -and (Get-ObjectPropertyValue $resumeReport 'RunId')) { $protected += "$($resumeReport.RunId)" }

        $selection = @(Select-ImportReportRetention -Run @(Get-ImportReportRun -Directory $directory) `
                -CurrentRunId $Context.RunId -CurrentStartedUtc $Context.RunStartedUtc -ProtectedRunId $protected `
                -MaximumAgeDays $days -KeepRuns $keep)

        foreach ($run in $selection) {
            $count = $run.Files.Count
            $noun = if ($count -eq 1) { 'file' } else { 'files' }
            if (-not (Test-ImportReportRemoval -Cmdlet $Cmdlet -Target $directory -Action "Remove report run $($run.Id) ($count $noun)")) {
                if ($whatIf) { $runsRemoved++; $filesRemoved += $count }
                continue
            }
            $removedHere = 0
            foreach ($path in $run.Files) {
                try {
                    Remove-Item -LiteralPath $path -Force -ErrorAction Stop -WhatIf:$false -Confirm:$false
                    $removedHere++
                } catch {
                    Write-Warning "Report retention could not remove '$path': $($_.Exception.Message)"
                }
            }
            if ($removedHere -gt 0) { $runsRemoved++; $filesRemoved += $removedHere }
        }
    } catch {
        Write-Warning "Report retention stopped: $($_.Exception.Message)"
    }

    $runNoun = if ($runsRemoved -eq 1) { 'run' } else { 'runs' }
    $fileNoun = if ($filesRemoved -eq 1) { 'file' } else { 'files' }
    $message = if ($runsRemoved -eq 0) {
        'Report retention: no earlier run to remove from the report directory.'
    } elseif ($whatIf) {
        "Report retention: $runsRemoved earlier $runNoun ($filesRemoved $fileNoun) would be removed from the report directory."
    } else {
        "Report retention: $runsRemoved earlier $runNoun ($filesRemoved $fileNoun) removed from the report directory."
    }
    Write-Information -MessageData $message -Tags 'SPListImport', 'ReportRetention'
    [pscustomobject]@{ Runs = $runsRemoved; Files = $filesRemoved; WhatIf = $whatIf }
}
