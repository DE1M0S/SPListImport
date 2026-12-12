BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:tabular = Join-Path $FixtureRoot 'tabular'

    function Read-Fixture {
        param([string] $Name, [hashtable] $Options = @{}, [string] $Format)
        $path = Join-Path $tabular $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options; F = $Format } {
            $format = if ($F) { $F } else { Resolve-ImportSourceFormat -Path $P }
            @(Read-ImportSourceRecord -Path $P -Format $format -Options $O)
        }
    }

    function Get-FixtureInfo {
        param([string] $Name, [hashtable] $Options = @{})
        $path = Join-Path $tabular $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } {
            Get-ImportSourceInfo -Path $P -Format (Resolve-ImportSourceFormat -Path $P) -Options $O
        }
    }
}

Describe 'CSV/TSV adapter' {
    Context 'parsing' {
        It 'reads a comma-separated file as strings, keeping 0042' {
            $records = Read-Fixture 'comma.csv'
            $records.Count | Should -Be 2
            @($records[0].Fields.Keys) | Should -Be @('Title', 'Amount', 'Code')
            $records[0].Fields['Amount'] | Should -BeExactly '12.5'
            $records[0].Fields['Code'] | Should -BeExactly '0042'
            $records[0].Fields['Code'] | Should -BeOfType ([string])
        }

        It 'handles quoted delimiters, line breaks and doubled quotes' {
            $records = Read-Fixture 'quoted-multiline.csv'
            $records.Count | Should -Be 3
            $records[0].Fields['Notes'] | Should -BeExactly "Line one`nline two"
            $records[0].Fields['Quote'] | Should -BeExactly 'He said "hi"'
            $records[1].Fields['Title'] | Should -BeExactly 'Beta, Inc.'
            $records[1].Fields['Quote'] | Should -BeNullOrEmpty
        }

        It 'locates the record after a multi-line field by its start line' {
            $records = Read-Fixture 'quoted-multiline.csv'
            $records[0].Locator.Display | Should -Be 'quoted-multiline.csv, line 2'
            $records[1].Locator.Parts.line | Should -Be 4
            $records[2].Locator.Parts.line | Should -Be 5
        }

        It 'reports an unterminated quote as a read issue' {
            $records = Read-Fixture 'unterminated.csv'
            $records.Count | Should -Be 1
            $records[0].Issues.Code | Should -Contain 'read-unterminated-quote'
        }
    }

    Context 'header row and empty rows' {
        It 'skips leading blank lines, keeps physical line numbers and counts only empty rows between data rows' {
            $records = Read-Fixture 'blank-lines.csv'
            $records.Count | Should -Be 3
            $records[0].Locator.Parts.line | Should -Be 4
            $records[1].Locator.Parts.line | Should -Be 5
            $records[1].Fields.Values | Where-Object { $null -ne $_ } | Should -BeNullOrEmpty
            $records[2].Locator.Parts.line | Should -Be 6
            $statistic = InModuleScope SPListImport -Parameters @{ R = $records } { Get-SourceReadStatistic -Record $R }
            $statistic.Empty | Should -Be 1
            $statistic.Candidates | Should -Be 2
        }

        It 'uses an explicit header line below title lines' {
            $records = Read-Fixture 'title-rows.csv' -Options @{ headerRow = 3 }
            @($records[0].Fields.Keys) | Should -Be @('Title', 'Amount')
            $records[0].Locator.Parts.line | Should -Be 4
        }

        It 'fails when the header line does not exist' {
            { Read-Fixture 'comma.csv' -Options @{ headerRow = 50 } } | Should -Throw -ErrorId 'SPListImport.HeaderNotFound'
        }

        It 'fails on data under an empty header and names the column' {
            { Read-Fixture 'empty-header.csv' } | Should -Throw -ErrorId 'SPListImport.DataUnderEmptyHeader' -ExpectedMessage '*Column 4*line 3*'
        }

        It 'fails on duplicate headers before any record' {
            { Read-Fixture 'duplicate-header.csv' } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage "*'Title' (position 1) and 'title' (position 3)*"
        }
    }

    Context 'delimiter selection' {
        It 'detects the semicolon of a German Excel export' {
            $records = Read-Fixture 'semicolon.csv'
            @($records[0].Fields.Keys) | Should -Be @('Titel', 'Betrag', 'Fällig')
            $records[0].Fields['Betrag'] | Should -BeExactly '12,5'
            (Get-FixtureInfo 'semicolon.csv').Details.delimiter | Should -Be ';'
        }

        It 'fails on an ambiguous header line and asks for the delimiter option' {
            { Read-Fixture 'ambiguous.csv' } | Should -Throw -ErrorId 'SPListImport.DelimiterAmbiguous' -ExpectedMessage '*delimiter option*'
        }

        It 'lets the delimiter option override detection' {
            $records = Read-Fixture 'ambiguous.csv' -Options @{ delimiter = ';' }
            $records[0].Fields['City, Country'] | Should -Be 'Berlin, DE'
        }

        It 'uses the tab for <Name> and keeps commas in values' -ForEach @(@{ Name = 'tab.tsv' }, @{ Name = 'tab.tab' }) {
            (Get-FixtureInfo $Name).Details.delimiter | Should -Be "`t"
            $records = Read-Fixture $Name
            $records[0].Fields['Title'] | Should -Be 'Alpha'
        }

        It 'reads a .tsv value with a comma inside unchanged' {
            (Read-Fixture 'tab.tsv')[0].Fields['City, Country'] | Should -Be 'Berlin, DE'
        }

        It 'reads a .txt file as tab-delimited without a format option' {
            (Get-FixtureInfo 'unicode-text.txt').Details.delimiter | Should -Be "`t"
            $records = Read-Fixture 'unicode-text.txt'
            $records.Count | Should -Be 2
            @($records[0].Fields.Keys) | Should -Be @('Title', 'Amount', 'City')
            $records[0].Fields['City'] | Should -Be 'Zürich'
            $records[1].Fields['City'] | Should -Be 'Genève'
        }

        It 'reads a single-column .txt file' {
            $records = Read-Fixture 'single-column.txt'
            @($records[0].Fields.Keys) | Should -Be @('Title')
            @($records | ForEach-Object { $_.Fields['Title'] }) | Should -Be @('Alpha', 'Beta')
        }

        It 'fails on a .txt header line with commas but no tab and suggests -Format csv' {
            { Get-FixtureInfo 'comma.txt' } |
                Should -Throw -ErrorId 'SPListImport.TextFileNotTabDelimited' -ExpectedMessage '*-Format csv*'
        }

        It 'fails on a .txt header line with semicolons but no tab' {
            $path = Join-Path $TestDrive 'semicolon.txt'
            Set-Content -Path $path -Value "Titel;Betrag`nAlpha;12,5"
            { InModuleScope SPListImport -Parameters @{ P = $path } { Get-ImportSourceInfo -Path $P -Format 'tsv' -Options @{} } } |
                Should -Throw -ErrorId 'SPListImport.TextFileNotTabDelimited'
        }

        It 'reads a comma .txt file with the delimiter option' {
            $records = Read-Fixture 'comma.txt' -Options @{ delimiter = ',' }
            $records[0].Fields['Amount'] | Should -Be '12.5'
        }

        It 'reads a comma .txt file with -Format csv' {
            $records = Read-Fixture 'comma.txt' -Format 'csv' -Options @{ format = 'csv' }
            $records[0].Fields['Due'] | Should -Be '2026-01-31'
        }

        It 'skips the guard with an explicit -Format tsv' {
            $records = Read-Fixture 'comma.txt' -Format 'tsv' -Options @{ format = 'tsv' }
            @($records[0].Fields.Keys) | Should -Be @('Title,Amount,Due')
        }

        It 'does not apply the guard to .tsv files' {
            $path = Join-Path $TestDrive 'comma.tsv'
            Copy-Item (Join-Path $tabular 'comma.txt') $path
            $records = InModuleScope SPListImport -Parameters @{ P = $path } { @(Read-ImportSourceRecord -Path $P -Format 'tsv' -Options @{}) }
            @($records[0].Fields.Keys) | Should -Be @('Title,Amount,Due')
        }

        It 'accepts tab as the delimiter option name' {
            (Read-Fixture 'tab.tsv' -Format 'csv' -Options @{ delimiter = 'tab' })[0].Fields['Amount'] | Should -Be '12.5'
        }
    }

    Context 'encoding' {
        It 'decodes UTF-8 with a BOM' {
            $records = Read-Fixture 'bom-utf8.csv'
            @($records[0].Fields.Keys)[0] | Should -BeExactly 'Title'
            $records[0].Fields['City'] | Should -Be 'München'
        }

        It 'decodes UTF-16 by its BOM' {
            (Read-Fixture 'utf16-bom.csv')[0].Fields['City'] | Should -Be 'Zürich'
        }

        It 'fails on Windows-1252 without the option and suggests the encoding option' {
            { Read-Fixture 'windows-1252.csv' } | Should -Throw -ErrorId 'SPListImport.SourceEncodingInvalid' -ExpectedMessage '*-Encoding*'
        }

        It 'reads Windows-1252 with the encoding option' {
            $records = Read-Fixture 'windows-1252.csv' -Options @{ encoding = 'windows-1252' }
            $records[0].Fields['Name'] | Should -Be 'Müller'
            $records[0].Fields['City'] | Should -Be 'Köln'
        }

        It 'rejects an unknown encoding name' {
            { Read-Fixture 'comma.csv' -Options @{ encoding = 'klingon-8' } } | Should -Throw -ErrorId 'SPListImport.EncodingNotSupported'
        }
    }

    Context 'field count' {
        It 'fills missing trailing values with null and flags extra values' {
            $records = Read-Fixture 'field-count.csv'
            $records[0].Fields['C'] | Should -BeNullOrEmpty
            $records[0].Issues.Count | Should -Be 0
            $records[1].Issues.Count | Should -Be 0
            $records[2].Locator.Parts.line | Should -Be 4
            $records[2].Issues[0].Code | Should -Be 'read-extra-values'
            $records[2].Issues[0].Message | Should -Be 'Expected 3 values but found 4.'
        }
    }

    Context 'registry' {
        It 'resolves <Extension> to <Format>' -ForEach @(
            @{ Extension = '.csv'; Format = 'csv' }, @{ Extension = '.tsv'; Format = 'tsv' }, @{ Extension = '.tab'; Format = 'tsv' },
            @{ Extension = '.txt'; Format = 'tsv' }, @{ Extension = '.TXT'; Format = 'tsv' }
        ) {
            InModuleScope SPListImport -Parameters @{ E = $Extension } { Resolve-ImportSourceFormat -Path "data$E" } | Should -Be $Format
        }

        It 'leaves the source file unchanged' {
            $path = Join-Path $TestDrive 'copy.csv'
            Copy-Item (Join-Path $tabular 'comma.csv') $path
            $before = Get-Item $path
            $hash = (Get-FileHash $path).Hash
            InModuleScope SPListImport -Parameters @{ P = $path } { @(Read-ImportSourceRecord -Path $P -Format 'csv') } | Out-Null
            (Get-FileHash $path).Hash | Should -Be $hash
            (Get-Item $path).LastWriteTimeUtc | Should -Be $before.LastWriteTimeUtc
        }
    }
}
