# V1 end-to-end flow (import-command: "V1 end-to-end flow") with mocked PnP.
# Pending until the stage changes are implemented: remove the -Skip below
# when add-tabular-source-adapters, add-sharepoint-connection-and-schema-discovery,
# add-column-mapping, add-value-converters, add-record-validation,
# add-dry-run-and-import-execution and add-import-reporting are in place.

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
            [pscustomobject]@{ InternalName = 'Title'; Title = 'Title'; TypeAsString = 'Text'; Required = $true; ReadOnlyField = $false; Hidden = $false }
            [pscustomobject]@{ InternalName = 'Budget'; Title = 'Budget'; TypeAsString = 'Currency'; Required = $false; ReadOnlyField = $false; Hidden = $false }
            [pscustomobject]@{ InternalName = 'Start'; Title = 'Start'; TypeAsString = 'DateTime'; Required = $false; ReadOnlyField = $false; Hidden = $false }
        )
        $script:reports = Join-Path $TestDrive 'reports'
    }

    It 'creates no item on the dry run and one item per valid record with -Execute' -Skip {
        $dryRun = Import-SPListData -Path $fixture -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports
        $dryRun.IsDryRun | Should -BeTrue
        $dryRun.Valid | Should -Be 2
        $dryRun.Invalid | Should -Be 1
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        $dryRun.ReportPath | Should -Exist

        $run = Import-SPListData -Path $fixture -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false
        $run.IsDryRun | Should -BeFalse
        $run.Created | Should -Be 2
        $run.Invalid | Should -Be 1
        $run.ReportPath | Should -Exist
    }
}
