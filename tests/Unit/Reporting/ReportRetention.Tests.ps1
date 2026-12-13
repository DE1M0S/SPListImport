# Report retention (add-report-retention): run discovery, selection, removal,
# -WhatIf, failures and the summary. Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'

    function Get-RunId([datetime] $StartedUtc, [string] $Suffix = 'a1b2') {
        $StartedUtc.ToString("yyyyMMdd'T'HHmmss'Z'", [cultureinfo]::InvariantCulture) + "-$Suffix"
    }

    # Creates the files of one earlier run; returns its run ID.
    function New-OldRun([string] $Directory, [double] $DaysAgo, [string] $Suffix = 'a1b2', [string[]] $Kind = @('report.json', 'records.csv'), [datetime] $From = [datetime]::UtcNow) {
        $id = Get-RunId $From.AddDays(-$DaysAgo) $Suffix
        $null = New-Item -ItemType Directory -Path $Directory -Force
        foreach ($k in $Kind) { '{}' | Set-Content -LiteralPath (Join-Path $Directory "$id.$k") }
        $id
    }

    function Get-Run([string] $Directory) {
        & (Get-Module SPListImport) { param($D) Get-ImportReportRun -Directory $D } $Directory
    }

    function Select-Run([object[]] $Run, [string] $CurrentRunId, [datetime] $CurrentStartedUtc, $Days, $Keep, [string[]] $Protected = @()) {
        @(& (Get-Module SPListImport) {
                param($R, $I, $S, $D, $K, $P)
                Select-ImportReportRetention -Run $R -CurrentRunId $I -CurrentStartedUtc $S -MaximumAgeDays $D -KeepRuns $K -ProtectedRunId $P
            } $Run $CurrentRunId $CurrentStartedUtc $Days $Keep $Protected)
    }

    function New-Source {
        $path = Join-Path $TestDrive 'tasks.csv'
        "Title`nKickoff`nReview" | Set-Content -LiteralPath $path
        $path
    }
}

Describe 'Run discovery (D1)' {
    It 'groups run files by run ID, reads the start time from the ID, and ignores other names and subdirectories' {
        $directory = Join-Path $TestDrive 'discover'
        $id = New-OldRun $directory 0 -Kind 'report.json', 'records.csv', 'failed.csv' -From ([datetime]::new(2025, 1, 1, 8, 0, 0, [DateTimeKind]::Utc))
        'x' | Set-Content (Join-Path $directory 'notes.txt')
        'x' | Set-Content (Join-Path $directory '20251399T080000Z-1a2b.report.json')   # month 13
        $null = New-Item -ItemType Directory -Path (Join-Path $directory "$id.archive")

        $runs = @(Get-Run $directory)

        $runs.Count | Should -Be 1
        $runs[0].Id | Should -Be $id
        $runs[0].StartedUtc | Should -Be ([datetime]::new(2025, 1, 1, 8, 0, 0, [DateTimeKind]::Utc))
        $runs[0].StartedUtc.Kind | Should -Be 'Utc'
        $runs[0].Files.Count | Should -Be 3
    }
}

Describe 'Updates file (add-upsert)' {
    It 'counts the updates file as a file of its run' {
        $directory = Join-Path $TestDrive 'updates'
        $id = New-OldRun $directory 0 -Kind 'report.json', 'records.csv', 'updates.csv'
        $runs = @(Get-Run $directory)
        $runs[0].Id | Should -Be $id
        @($runs[0].Files | ForEach-Object { [System.IO.Path]::GetFileName($_) } | Sort-Object) |
            Should -Be @("$id.records.csv", "$id.report.json", "$id.updates.csv")
    }
}

Describe 'Selection (D2-D4)' {
    BeforeAll {
        $script:now = [datetime]::new(2026, 6, 1, 12, 0, 0, [DateTimeKind]::Utc)
        $script:current = Get-RunId $now 'ffff'
        function New-Run([double] $DaysAgo, [string] $Suffix = 'a1b2') {
            [pscustomobject]@{ Id = Get-RunId $now.AddDays(-$DaysAgo) $Suffix; StartedUtc = $now.AddDays(-$DaysAgo); Files = @('x') }
        }
    }

    It 'removes runs older than 30 days and keeps the one from 10 days ago' {
        $runs = @(New-Run 10; New-Run 31; New-Run 45)
        $selected = Select-Run $runs $current $now 30 $null
        @($selected.Id) | Should -Be @($runs[2].Id, $runs[1].Id)
    }

    It 'measures the age from the current run start, not from the clock: exactly 30 days is kept' {
        $selected = Select-Run @(New-Run 30) $current $now 30 $null
        $selected | Should -BeNullOrEmpty
    }

    It 'keeps the current run and the 2 newest earlier runs with "keep 3"' {
        $runs = @(1..5 | ForEach-Object { New-Run $_ })
        $selected = Select-Run $runs $current $now $null 3
        @($selected.Id) | Should -Be @($runs[4].Id, $runs[3].Id, $runs[2].Id)
    }

    It 'counts the current run among the kept runs even if it already has files' {
        $runs = @([pscustomobject]@{ Id = $current; StartedUtc = $now; Files = @('x') }; New-Run 1; New-Run 2)
        $selected = Select-Run $runs $current $now $null 2
        @($selected.Id) | Should -Be @($runs[2].Id)
    }

    It 'orders runs of the same second by run ID' {
        $runs = @(New-Run 1 'aaaa'; New-Run 1 'bbbb')
        $selected = Select-Run $runs $current $now $null 2
        @($selected.Id) | Should -Be @($runs[0].Id)
    }

    It 'removes a run if either rule selects it' {
        $runs = @(New-Run 2; New-Run 3; New-Run 40; New-Run 50)
        $selected = Select-Run $runs $current $now 30 10
        @($selected.Id) | Should -Be @($runs[3].Id, $runs[2].Id)
    }

    It 'never selects a protected (resumed) run, but counts it toward the runs to keep' {
        $runs = @(New-Run 1; New-Run 2; New-Run 40)
        $selected = Select-Run $runs $current $now 30 2 -Protected $runs[2].Id
        @($selected.Id) | Should -Be @($runs[1].Id)
    }

    It 'selects nothing without a rule' {
        Select-Run @(New-Run 400) $current $now $null $null | Should -BeNullOrEmpty
    }
}

Describe 'Retention in Import-SPListData' {
    BeforeEach {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text' -Required) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:directory = Join-Path $TestDrive "reports-$([guid]::NewGuid().ToString('N'))"
        $script:source = New-Source
    }

    It 'removes nothing without a retention rule' {
        $old = New-OldRun $directory 400
        $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory 6>$null
        @(Get-ChildItem $directory -Filter "$old.*").Count | Should -Be 2
    }

    It 'writes its own reports first, then removes older runs in a dry run, without a prompt' {
        $young = New-OldRun $directory 10 'aaaa'
        $old1 = New-OldRun $directory 31 'bbbb'
        $old2 = New-OldRun $directory 45 'cccc' -Kind 'report.json'

        $info = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 6>&1 |
            Where-Object { $_ -is [System.Management.Automation.InformationRecord] }
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory 6>$null

        @(Get-ChildItem $directory -Filter "$young.*").Count | Should -Be 2
        @(Get-ChildItem $directory -Filter "$old1.*").Count | Should -Be 0
        @(Get-ChildItem $directory -Filter "$old2.*").Count | Should -Be 0
        $messages = @($info | ForEach-Object { "$($_.MessageData)" })
        $summary = [array]::IndexOf($messages, 'Report retention: 2 earlier runs (3 files) removed from the report directory.')
        $summary | Should -BeGreaterThan -1
        $lastReportFile = [array]::LastIndexOf(@($messages | ForEach-Object { $_ -like 'Report file:*' }), $true)
        $summary | Should -BeGreaterThan $lastReportFile
        ($info | Where-Object { $_.MessageData -like 'Report retention:*' }).Tags | Should -Contain 'ReportRetention'
        $result.ReportFiles.Count | Should -BeGreaterThan 0
    }

    It 'keeps only the newest runs with -ReportRetentionRuns, the current run included' {
        $ids = @(1..5 | ForEach-Object { New-OldRun $directory $_ ('{0:x4}' -f $_) })
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionRuns 3 6>$null
        $remaining = @(Get-Run $directory | ForEach-Object Id | Sort-Object)
        $remaining | Should -Be @(@($ids[1], $ids[0], $result.RunId) | Sort-Object)
    }

    It 'takes the retention from the profile, and the command line wins' {
        $old = New-OldRun $directory 100
        $mid = New-OldRun $directory 50 'bbbb'
        $profilePath = Join-Path $TestDrive "retention-$([guid]::NewGuid().ToString('N')).json"
        '{ "schemaVersion": 1, "options": { "reportRetentionDays": 90 } }' | Set-Content $profilePath

        $null = Import-SPListData -ProfilePath $profilePath -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory 6>$null
        @(Get-ChildItem $directory -Filter "$old.*").Count | Should -Be 0
        @(Get-ChildItem $directory -Filter "$mid.*").Count | Should -Be 2

        $null = Import-SPListData -ProfilePath $profilePath -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 6>$null
        @(Get-ChildItem $directory -Filter "$mid.*").Count | Should -Be 0
    }

    It 'leaves other files and subdirectories untouched' {
        $old = New-OldRun $directory 0 '1a2b' -From ([datetime]::new(2025, 1, 1, 8, 0, 0, [DateTimeKind]::Utc))
        'notes' | Set-Content (Join-Path $directory 'notes.txt')
        $archive = New-Item -ItemType Directory -Path (Join-Path $directory 'archive')
        $archived = New-OldRun $archive.FullName 0 '3c4d' -From ([datetime]::new(2024, 1, 1, 8, 0, 0, [DateTimeKind]::Utc))

        $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 6>$null

        Test-Path (Join-Path $directory '20250101T080000Z-1a2b.report.json') | Should -BeFalse
        Test-Path (Join-Path $directory '20250101T080000Z-1a2b.records.csv') | Should -BeFalse
        Get-Content (Join-Path $directory 'notes.txt') | Should -Be 'notes'
        @(Get-ChildItem $archive -Filter "$archived.*").Count | Should -Be 2
    }

    It 'removes nothing under -WhatIf and reports what would be removed' {
        $old1 = New-OldRun $directory 31 'aaaa'
        $old2 = New-OldRun $directory 45 'bbbb'
        $info = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 -WhatIf 6>&1 |
            Where-Object { $_ -is [System.Management.Automation.InformationRecord] }
        @(Get-ChildItem $directory -Filter "$old1.*").Count | Should -Be 2
        @(Get-ChildItem $directory -Filter "$old2.*").Count | Should -Be 2
        @($info.MessageData) | Should -Contain 'Report retention: 2 earlier runs (4 files) would be removed from the report directory.'
    }

    It 'warns about a file it cannot remove, removes the others, and keeps the run result' {
        $old = New-OldRun $directory 40 -Kind 'report.json', 'records.csv', 'issues.csv'
        $locked = Join-Path $directory "$old.records.csv"
        # Pester 6 needs a default mock; it removes the file for real.
        Mock -ModuleName SPListImport Remove-Item { Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath -Force }
        Mock -ModuleName SPListImport Remove-Item { throw 'The file is in use.' } -ParameterFilter { $LiteralPath -eq $locked }

        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 `
            -WarningVariable warnings 6>$null 3>$null

        @($warnings | Where-Object { "$_" -like "*could not remove '$locked'*" }).Count | Should -Be 1
        Test-Path $locked | Should -BeTrue
        Test-Path (Join-Path $directory "$old.report.json") | Should -BeFalse
        Test-Path (Join-Path $directory "$old.issues.csv") | Should -BeFalse
        $result.Valid | Should -Be 2
        $result.IsDryRun | Should -BeTrue
    }

    It 'removes older runs after a real import confirmed with -Confirm:$false' {
        $old = New-OldRun $directory 40
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionDays 30 `
            -Execute -Confirm:$false 6>$null 3>$null
        $result.IsDryRun | Should -BeFalse
        @(Get-ChildItem $directory -Filter "$old.*").Count | Should -Be 0
        @(Get-ChildItem $directory -Filter "$($result.RunId).*").Count | Should -BeGreaterThan 0
    }

    It 'rejects 0 before connecting' {
        { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportRetentionRuns 0 } |
            Should -Throw -ExpectedMessage '*at least 1*'
        @(Get-PnPMockCall).Count | Should -Be 0
    }

    It 'records the retention options in the report' {
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -ReportRetentionRuns 5 6>$null
        $report = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
        $report.options.options.reportRetentionRuns | Should -Be 5
        $report.options.options.reportRetentionDays | Should -BeNullOrEmpty
    }
}

Describe 'Protected runs and what-if listing' {
    It 'keeps an old resumed run and names each run under -WhatIf' {
        $directory = Join-Path $TestDrive 'protected'
        $resumed = New-OldRun $directory 40 'aaaa'
        $other = New-OldRun $directory 41 'bbbb'
        $result = InModuleScope SPListImport -Parameters @{ D = $directory; R = $resumed } {
            $options = Get-ImportOption -BoundParameters @{ ReportDirectory = $D; ReportRetentionDays = 30 }
            $context = @{
                Options = $options; RunId = $null; RunStartedUtc = [datetime]::UtcNow
                ResumeReport = [pscustomobject]@{ RunId = $R }
            }
            Initialize-ImportRunIdentity -Context $context
            $WhatIfPreference = $true
            $listed = Invoke-ImportReportRetention -Context $context 6>&1
            $WhatIfPreference = $false
            $done = Invoke-ImportReportRetention -Context $context 6>$null
            @{ Listed = @($listed | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$($_.MessageData)" }); Done = $done }
        }
        @($result.Listed | Where-Object { $_ -like "What if:*Remove report run $other (2 files)*" }).Count | Should -Be 1
        @($result.Listed | Where-Object { $_ -like "*$resumed*" }).Count | Should -Be 0
        $result.Done.Runs | Should -Be 1
        @(Get-ChildItem $directory -Filter "$resumed.*").Count | Should -Be 2
        @(Get-ChildItem $directory -Filter "$other.*").Count | Should -Be 0
    }
}
