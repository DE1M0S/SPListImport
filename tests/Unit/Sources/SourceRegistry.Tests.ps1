BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'
}

Describe 'Source format selection' {
    It 'derives <Expected> from <File> case-insensitively' -ForEach @(
        @{ File = 'projects.xlsx'; Expected = 'xlsx' }
        @{ File = 'PROJECTS.XLSX'; Expected = 'xlsx' }
        @{ File = 'contacts.Csv'; Expected = 'csv' }
        @{ File = 'export.tsv'; Expected = 'tsv' }
    ) {
        InModuleScope SPListImport -Parameters @{ File = $File } { Resolve-ImportSourceFormat -Path $File } | Should -Be $Expected
    }

    It 'lets an explicit format override the extension' {
        InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'export.txt' -Format 'CSV' } | Should -Be 'csv'
        InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'export.csv' -Format 'tsv' } | Should -Be 'tsv'
    }

    It 'lists the supported formats for an unknown extension' {
        { InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'data.xls' } } |
            Should -Throw -ErrorId 'SPListImport.UnsupportedFormat' -ExpectedMessage '*Supported formats: xlsx, csv, tsv*'
    }

    It 'lists the supported formats for an unknown explicit format' {
        { InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'data.csv' -Format 'parquet' } } |
            Should -Throw -ErrorId 'SPListImport.UnsupportedFormat' -ExpectedMessage '*Supported formats: xlsx, csv, tsv*'
    }

    It 'fails on a comma-delimited .txt file before any PnP cmdlet is called' {
        Register-PnPMock
        $txt = Join-Path $TestDrive 'export.txt'
        Set-Content -Path $txt -Value "Title,Amount`nAlpha,12.5"

        { Import-SPListData -Path $txt -SiteUrl $siteUrl -List 'Projects' } |
            Should -Throw -ErrorId 'SPListImport.TextFileNotTabDelimited*' -ExpectedMessage '*-Format csv*'
        Get-PnPMockCall | Should -BeNullOrEmpty
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'fails on an unsupported source before any PnP cmdlet is called' {
        Register-PnPMock
        $xls = Join-Path $TestDrive 'data.xls'
        Set-Content -Path $xls -Value 'fixture'

        { Import-SPListData -Path $xls -SiteUrl $siteUrl -List 'Projects' } |
            Should -Throw -ErrorId 'SPListImport.UnsupportedFormat*' -ExpectedMessage '*Supported formats*'
        Get-PnPMockCall | Should -BeNullOrEmpty
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }
}

Describe 'Registry extensibility with a test-only adapter' {
    BeforeAll {
        InModuleScope SPListImport {
            # A fake adapter, registered without changing any registry code.
            Register-ImportSourceAdapter -Format 'fake' -Extension '.fake' -InfoCommand {
                param($Path, $Options)
                [pscustomobject]@{ FieldNames = @('Title', 'Amount'); Details = @{ option = $Options['marker'] } }
            } -ReadCommand {
                param($Path, $Options)
                $null = $Options
                foreach ($row in 1..3) {
                    $record = New-SourceRecord -Source (Split-Path -Leaf $Path) -Display "$(Split-Path -Leaf $Path), item $row" -Parts @{ item = $row }
                    Set-SourceRecordField -Record $record -Name 'Title' -RawValue $(if ($row -eq 2) { ' ' } else { "Item $row" })
                    Set-SourceRecordField -Record $record -Name 'Amount' -RawValue $(if ($row -eq 2) { $null } else { $row * 1.5 })
                    $record
                }
            }
        }
        $script:fakeSource = Join-Path $TestDrive 'data.fake'
        Set-Content -Path $fakeSource -Value 'fixture'
    }

    AfterAll {
        InModuleScope SPListImport { Unregister-ImportSourceAdapter -Format 'fake' }
    }

    It 'resolves the new format from its extension and lists it as supported' {
        InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'x.FAKE' } | Should -Be 'fake'
        InModuleScope SPListImport { Get-ImportSourceFormat } | Should -Contain 'fake'
    }

    It 'returns source info and records through the engine-facing functions' {
        $info = InModuleScope SPListImport -Parameters @{ P = $fakeSource } {
            Get-ImportSourceInfo -Path $P -Format 'fake' -Options @{ marker = 'm' }
        }
        $info.FieldNames | Should -Be @('Title', 'Amount')
        $info.Details.option | Should -Be 'm'

        $records = InModuleScope SPListImport -Parameters @{ P = $fakeSource } { Read-ImportSourceRecord -Path $P -Format 'fake' }
        $records.Count | Should -Be 3
        $records[0].Locator.Display | Should -Be 'data.fake, item 1'
        $records[2].Fields['Amount'] | Should -Be 4.5d
    }

    It 'feeds the read stage: empty records are marked and statistics are kept' {
        $context = InModuleScope SPListImport -Parameters @{ P = $fakeSource } {
            $options = Get-ImportOption -BoundParameters @{ Path = $P; List = 'Projects'; SiteUrl = 'https://contoso.sharepoint.com/sites/Projects' }
            $context = @{
                Options       = $options
                Format        = Assert-ImportSource -Options $options
                Records       = [System.Collections.Generic.List[object]]::new()
                ReadStatistic = $null
            }
            Read-ImportSource -Context $context -InformationAction SilentlyContinue
            $context
        }

        $context.Format | Should -Be 'fake'
        $context.Records.Count | Should -Be 3
        $context.Records[1].Status | Should -Be 'Empty'
        $context.Records[0].Status | Should -BeNullOrEmpty
        $context.ReadStatistic.Read | Should -Be 3
        $context.ReadStatistic.Empty | Should -Be 1
        $context.ReadStatistic.Candidates | Should -Be 2
    }
}
