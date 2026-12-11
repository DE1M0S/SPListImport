BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function Set-PlannedStatus {
        # Planned outcome per record: Empty/Invalid are set by validation,
        # Failed/Unknown by the write stage, anything else becomes Valid/Created.
        # Mock bodies run in this test file's scope, so they read it from here.
        param([string[]] $Status)
        $script:TestPlannedStatus = $Status
    }

    function Get-StageCall {
        (Get-PnPMockCall).Command
    }
}

Describe 'Import engine' {
    BeforeEach {
        # The session is already signed in to the site (Connect-PnPOnline beforehand).
        Register-PnPMock -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        $script:source = Join-Path $TestDrive 'projects.xlsx'
        Set-Content -Path $source -Value 'fixture'
        Set-PlannedStatus -Status (@('Valid') * 3)

        Mock -ModuleName SPListImport Read-ImportSource {
            Add-PnPMockCall -Command 'Read-ImportSource'
            foreach ($planned in $script:TestPlannedStatus) {
                $Context.Records.Add([pscustomobject]@{ Planned = $planned; Status = $null; ItemId = $null })
            }
        }
        Mock -ModuleName SPListImport Get-ImportTargetSchema {
            Add-PnPMockCall -Command 'Get-ImportTargetSchema'
            $Context.Schema = @()
        }
        Mock -ModuleName SPListImport Invoke-ImportMapping { Add-PnPMockCall -Command 'Invoke-ImportMapping' }
        Mock -ModuleName SPListImport ConvertTo-ImportValue { Add-PnPMockCall -Command 'ConvertTo-ImportValue' }
        Mock -ModuleName SPListImport Test-ImportRecord {
            Add-PnPMockCall -Command 'Test-ImportRecord'
            foreach ($record in $Context.Records) {
                $record.Status = if ($record.Planned -in 'Empty', 'Invalid') { $record.Planned } else { 'Valid' }
            }
        }
        # Output steps after the write stage (tested in ImportExecution.Tests.ps1).
        Mock -ModuleName SPListImport New-ImportRunOutput { [pscustomobject]@{ Counts = $null; Records = @() } }
        Mock -ModuleName SPListImport Write-ImportRunSummary {}
        Mock -ModuleName SPListImport Write-ImportFailedRecord { $null }
        Mock -ModuleName SPListImport Start-ImportJournal { }
        Mock -ModuleName SPListImport Complete-ImportLeftoverJournal { }
        Mock -ModuleName SPListImport Complete-ImportUserResolution {
            Add-PnPMockCall -Command 'Complete-ImportUserResolution' -Parameter @{ IsDryRun = $Context.IsDryRun }
        }
        Mock -ModuleName SPListImport Write-ImportRecord {
            $unvalidated = @($Context.Records | Where-Object { $null -eq $_.Status }).Count
            Add-PnPMockCall -Command 'Write-ImportRecord' -Parameter @{ Unvalidated = $unvalidated }
            foreach ($record in $Context.Records | Where-Object Status -EQ 'Valid') {
                if ($record.Planned -in 'Failed', 'Unknown') {
                    $record.Status = $record.Planned
                    continue
                }
                # Mock bodies run in the test scope; call Add-PnPListItem from
                # inside the module, as the real write stage will.
                $record.ItemId = & (Get-Module SPListImport) {
                    param($List, $Connection)
                    (Add-PnPListItem -List $List -Values @{} -Connection $Connection).Id
                } $Context.Options.listName $Context.Connection
                $record.Status = 'Created'
            }
        }
        Mock -ModuleName SPListImport Write-ImportReport {
            Add-PnPMockCall -Command 'Write-ImportReport'
            Join-Path $Context.Options.run.reportDirectory 'import-report.json'
        }
    }

    Context 'stage order' {
        It 'runs read, schema discovery, mapping, conversion, validation and report on a dry run' {
            Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' | Out-Null
            Get-StageCall | Should -Be @(
                'Read-ImportSource', 'Get-PnPConnection', 'Get-ImportTargetSchema', 'Invoke-ImportMapping',
                'ConvertTo-ImportValue', 'Test-ImportRecord', 'Write-ImportReport')
        }

        It 'validates all 500 records before the first item is created' {
            Set-PlannedStatus -Status (@('Valid') * 500)
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false

            $calls = Get-StageCall
            $calls.IndexOf('Write-ImportRecord') | Should -BeGreaterThan $calls.IndexOf('Test-ImportRecord')
            # Users not yet in the site are added after confirmation, right before the first write.
            $calls.IndexOf('Complete-ImportUserResolution') | Should -Be ($calls.IndexOf('Write-ImportRecord') - 1)
            (Get-PnPMockCall -Command 'Complete-ImportUserResolution').Parameters.IsDryRun | Should -BeFalse
            $calls.IndexOf('Write-ImportRecord') | Should -BeLessThan $calls.IndexOf('Write-ImportReport')
            (Get-PnPMockCall -Command 'Write-ImportRecord').Parameters.Unvalidated | Should -Be 0
            @(Get-PnPMockCall -Command 'Add-PnPListItem').Count | Should -Be 500
            $result.Created | Should -Be 500
        }
    }

    Context 'dry run unless -Execute' {
        It 'rejects a profile that tries to start a real import, and writes nothing' {
            $profilePath = Join-Path $TestDrive 'profile.json'
            @{
                schemaVersion = 1; siteUrl = $siteUrl; listName = 'Projects'; source = @{ path = $source }
                dryRun = $false; execute = $true
                run = @{ execute = $true }
                options = @{ dryRun = $false; execute = $true; continueOnError = $true }
            } | ConvertTo-Json -Depth 5 | Set-Content $profilePath

            { Import-SPListData -ProfilePath $profilePath } | Should -Throw -ErrorId 'SPListImport.ProfileInvalid,Import-SPListData'

            Should -Invoke -ModuleName SPListImport Write-ImportRecord -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        }

        It 'never takes execute from profile data, even past validation' {
            # Second safeguard: the options builder reads no run.* value from a profile.
            $options = InModuleScope SPListImport {
                Get-ImportOption -BoundParameters @{} -ImportProfile @{
                    schemaVersion = 1; dryRun = $false; execute = $true
                    run = @{ execute = $true }; options = @{ dryRun = $false; execute = $true }
                }
            }
            $options.run.execute | Should -BeFalse
        }

        It 'does not write with -Execute -WhatIf' {
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -WhatIf
            $result.IsDryRun | Should -BeTrue
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        }

        It 'writes with -Execute after confirmation' {
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false
            $result.IsDryRun | Should -BeFalse
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 3 -Exactly
        }
    }

    Context 'early failure before connecting' {
        It 'stops on a missing source with SPListImport.SourceNotFound' {
            { Import-SPListData -Path (Join-Path $TestDrive 'missing.xlsx') -SiteUrl $siteUrl -List 'Projects' } |
                Should -Throw -ErrorId 'SPListImport.SourceNotFound*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'stops on an unsupported extension with SPListImport.UnsupportedFormat' {
            $ods = Join-Path $TestDrive 'projects.ods'
            Set-Content -Path $ods -Value 'fixture'
            { Import-SPListData -Path $ods -SiteUrl $siteUrl -List 'Projects' } |
                Should -Throw -ErrorId 'SPListImport.UnsupportedFormat*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'stops on an unsupported profile format with SPListImport.UnsupportedFormat' {
            $profilePath = Join-Path $TestDrive 'profile.json'
            @{ schemaVersion = 1; siteUrl = $siteUrl; listName = 'Projects'; source = @{ path = $source; format = 'parquet' } } |
                ConvertTo-Json | Set-Content $profilePath
            { Import-SPListData -ProfilePath $profilePath } | Should -Throw -ErrorId 'SPListImport.UnsupportedFormat*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'stops on an invalid profile with SPListImport.ProfileInvalid' {
            $profilePath = Join-Path $TestDrive 'broken.json'
            Set-Content -Path $profilePath -Value '{ "listName": '
            { Import-SPListData -ProfilePath $profilePath -Path $source -SiteUrl $siteUrl } |
                Should -Throw -ErrorId 'SPListImport.ProfileInvalid*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
        }

        It 'stops on a missing profile with SPListImport.ProfileNotFound' {
            { Import-SPListData -ProfilePath (Join-Path $TestDrive 'nope.json') } |
                Should -Throw -ErrorId 'SPListImport.ProfileNotFound*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }
    }

    Context 'result object and errors' {
        It 'reports dry-run counts: 10 records, 1 empty, 2 invalid' {
            Set-PlannedStatus -Status (@('Empty') + @('Invalid') * 2 + @('Valid') * 7)
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects'

            $result.PSObject.TypeNames | Should -Contain 'SPListImport.ImportResult'
            $result.IsDryRun | Should -BeTrue
            $result.Total | Should -Be 10
            $result.Empty | Should -Be 1
            $result.Invalid | Should -Be 2
            $result.Valid | Should -Be 7
            $result.Created | Should -Be 0
            $result.Failed | Should -Be 0
            $result.Unknown | Should -Be 0
            $result.Source | Should -Be $source
            $result.SiteUrl | Should -Be $siteUrl
            $result.List | Should -Be 'Projects'
            $result.Format | Should -Be 'xlsx'
            $result.ReportPath | Should -Be (Join-Path $global:PSDefaultParameterValues['Import-SPListData:ReportDirectory'] 'import-report.json')
        }

        It 'returns the result without throwing when some records failed' {
            Set-PlannedStatus -Status (@('Valid') * 8 + @('Failed') * 2)
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false

            $result.IsDryRun | Should -BeFalse
            $result.Created | Should -Be 8
            $result.Failed | Should -Be 2
        }

        It 'ends an incomplete run with a terminating error with a stable ErrorId' {
            Mock -ModuleName SPListImport Get-ImportTargetSchema {
                throw (& (Get-Module SPListImport) { New-ImportError -Name 'ListNotFound' -Category ObjectNotFound -Message 'The list was not found.' })
            }
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ErrorAction SilentlyContinue } |
                Should -Throw -ErrorId 'SPListImport.ListNotFound*'
        }

        It 'reports a not yet implemented stage as SPListImport.StageNotImplemented' {
            Mock -ModuleName SPListImport Read-ImportSource {
                throw (& (Get-Module SPListImport) { New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -Message 'stub' })
            }
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' } |
                Should -Throw -ErrorId 'SPListImport.StageNotImplemented*'
        }
    }
}
