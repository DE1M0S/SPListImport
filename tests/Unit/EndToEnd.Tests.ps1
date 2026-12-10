# V1 end-to-end flow (import-command: "V1 end-to-end flow") with mocked PnP:
# every stage is real, from reading the XLSX file to writing the report.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'
}

Describe 'V1 end-to-end flow: dry run, then -Execute' -Tag 'EndToEnd' {
    BeforeEach {
        $script:fixture = Join-Path $TestDrive 'projects.xlsx'
        @(
            [pscustomobject]@{ Title = 'Website relaunch'; Budget = 12000; Start = [datetime]'2026-01-15' }
            [pscustomobject]@{ Title = 'Intranet migration'; Budget = 'n/a'; Start = [datetime]'2026-02-01' }
            [pscustomobject]@{ Title = 'CRM rollout'; Budget = 30000; Start = [datetime]'2026-03-01' }
        ) | Export-Excel -Path $fixture -WorksheetName 'Projects'

        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Budget' -Type 'Currency'
            New-PnPMockField -InternalName 'Start' -Type 'DateTime'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        $script:reports = Join-Path $TestDrive 'reports'
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:Queue = 0
        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = 0
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem { $script:Queue++ }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            foreach ($n in 1..$script:Queue) { [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f (10 + $n)) } }
        }
    }

    It 'creates no item on the dry run and one item per valid record with -Execute' {
        $dryRun = Import-SPListData -Path $fixture -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports 6>$null
        $dryRun.IsDryRun | Should -BeTrue
        $dryRun.Valid | Should -Be 2
        $dryRun.Invalid | Should -Be 1
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        $dryRun.ReportPath | Should -Exist

        $run = Import-SPListData -Path $fixture -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false 6>$null
        $run.IsDryRun | Should -BeFalse
        $run.Created | Should -Be 2
        $run.Invalid | Should -Be 1
        $run.ReportPath | Should -Exist
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 2 -Exactly
        $report = Get-Content -Raw $run.ReportPath | ConvertFrom-Json
        @($report.records.status) | Should -Be @('Created', 'Invalid', 'Created')
        @($report.records.itemId) | Should -Be @(11, $null, 12)
        $report.records[1].locator.display | Should -BeLike '*row 3'
    }
}
