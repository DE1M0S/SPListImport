BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    function Read-Xlsx {
        param([string] $Path, [hashtable] $Options = @{})
        InModuleScope SPListImport -Parameters @{ P = $Path; O = $Options } { @(Read-ImportSourceRecord -Path $P -Format 'xlsx' -Options $O) }
    }
}

Describe 'XLSX fixture helper' {
    It 'writes cells that reopen with the expected types' {
        $path = Join-Path $TestDrive 'helper.xlsx'
        New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{
                    'A1' = '0042'; 'B1' = @{ Date = '2024-03-01' }; 'C1' = @{ Error = '#N/A' }; 'D1' = @{ Formula = 'A1&"x"' }; 'E1' = $true
                } }) | Out-Null

        $package = [OfficeOpenXml.ExcelPackage]::new([System.IO.FileInfo] $path)
        try {
            $sheet = $package.Workbook.Worksheets['S']
            $sheet.Cells['A1'].Value | Should -BeExactly '0042'
            $sheet.Cells['B1'].Value | Should -BeOfType ([double])
            $sheet.Cells['B1'].Style.Numberformat.Format | Should -Be 'yyyy-mm-dd'
            $sheet.Cells['C1'].Value | Should -BeOfType ([OfficeOpenXml.ExcelErrorValue])
            $sheet.Cells['D1'].Value | Should -BeNullOrEmpty
            $sheet.Cells['D1'].Formula | Should -Be 'A1&"x"'
            $sheet.Cells['E1'].Value | Should -BeTrue
        } finally {
            $package.Dispose()
        }
    }
}

Describe 'XLSX adapter' {
    Context 'worksheet selection' {
        BeforeAll {
            $script:workbook = Join-Path $TestDrive 'sheets.xlsx'
            New-XlsxFixture -Path $workbook -Worksheet @(
                @{ Name = 'Sheet1'; Cells = @{ 'A1' = 'Title'; 'A2' = 'From Sheet1' } }
                @{ Name = 'Data'; Cells = @{ 'A1' = 'Title'; 'A2' = 'From Data' } }
            ) | Out-Null
        }

        It 'reads the first worksheet by default' {
            (Read-Xlsx $workbook)[0].Fields['Title'] | Should -Be 'From Sheet1'
        }

        It 'reads the named worksheet' {
            (Read-Xlsx $workbook -Options @{ worksheet = 'Data' })[0].Fields['Title'] | Should -Be 'From Data'
        }

        It 'lists the existing worksheets when the named one is missing' {
            { Read-Xlsx $workbook -Options @{ worksheet = 'Import' } } |
                Should -Throw -ErrorId 'SPListImport.WorksheetNotFound' -ExpectedMessage '*Sheet1, Data*'
        }

        It 'opens the file read-only: content and timestamp are unchanged' {
            $hash = (Get-FileHash $workbook).Hash
            $time = (Get-Item $workbook).LastWriteTimeUtc
            Read-Xlsx $workbook | Out-Null
            (Get-FileHash $workbook).Hash | Should -Be $hash
            (Get-Item $workbook).LastWriteTimeUtc | Should -Be $time
        }

        It 'fails with SPListImport.SourceUnreadable for a file that is not a workbook' {
            $bad = Join-Path $TestDrive 'bad.xlsx'
            Set-Content -Path $bad -Value 'not a zip'
            { Read-Xlsx $bad } | Should -Throw -ErrorId 'SPListImport.SourceUnreadable'
        }

        It 'explains why <Case> cannot be read' -ForEach @(
            @{ Case = 'an encrypted workbook'; Kind = 'encrypted'; Expected = '*encrypted workbook (a password, a sensitivity label or rights management*' }
            @{ Case = 'an Excel 97-2003 workbook'; Kind = 'xls'; Expected = '*Excel 97-2003 workbook (.xls)*' }
            @{ Case = 'an HTML file'; Kind = 'html'; Expected = '*HTML or XML file*' }
            @{ Case = 'a damaged package'; Kind = 'zip'; Expected = '*workbook package cannot be read (*Strict Open XML*' }
            @{ Case = 'a text file'; Kind = 'text'; Expected = '*It is not an XLSX workbook (*' }
        ) {
            $bad = Join-Path $TestDrive "$Kind.xlsx"
            $ole = [byte[]] (0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1) + [byte[]]::new(504)
            $bytes = switch ($Kind) {
                'encrypted' { $ole + [System.Text.Encoding]::Unicode.GetBytes('EncryptionInfo EncryptedPackage') }
                'xls' { $ole + [System.Text.Encoding]::Unicode.GetBytes('Workbook') }
                'html' { [System.Text.Encoding]::UTF8.GetBytes("`r`n<html><body><table></table></body></html>") }
                'zip' { [byte[]] (0x50, 0x4B, 0x03, 0x04) + [byte[]]::new(64) }
                'text' { [System.Text.Encoding]::UTF8.GetBytes('Title;Code') }
            }
            [System.IO.File]::WriteAllBytes($bad, [byte[]] @($bytes))
            { Read-Xlsx $bad } | Should -Throw -ErrorId 'SPListImport.SourceUnreadable' -ExpectedMessage "'$Kind.xlsx' cannot be read as an XLSX workbook. $Expected"
        }
    }

    Context 'cell values and locators' {
        BeforeAll {
            $script:cells = Join-Path $TestDrive 'cells.xlsx'
            $spec = @{
                'A1' = 'Title'; 'B1' = 'Amount'; 'C1' = 'Due'; 'D1' = 'Done'; 'E1' = 'Code'; 'F1' = 'Calc'
                'A2' = 'Alpha'; 'B2' = 12.5; 'C2' = @{ Date = '2024-03-01' }; 'D2' = $true; 'E2' = '0042'
                'A3' = 'Beta'; 'B3' = @{ Number = 0.1 }; 'C3' = @{ Number = 45352; Format = 'dd.mm.yyyy' }; 'D3' = $false
                'A9' = 'Error row'; 'B9' = @{ Error = '#DIV/0!' }
                'A10' = 'Formula row'; 'F10' = @{ Formula = 'B2*2' }
                'A17' = 'Row 17'; 'C17' = @{ Date = '2024-12-24 18:30'; Format = 'yyyy-mm-dd hh:mm' }
            }
            New-XlsxFixture -Path $cells -Worksheet @(@{ Name = 'Import'; Cells = $spec }) | Out-Null
            $script:records = Read-Xlsx $cells
            $script:byRow = @{}
            foreach ($record in $records) { $byRow[$record.Locator.Parts.row] = $record }
        }

        It 'maps text to string, numbers to decimal and booleans to bool' {
            $byRow[2].Fields['Title'] | Should -BeExactly 'Alpha'
            $byRow[2].Fields['Amount'] | Should -BeOfType ([decimal])
            $byRow[2].Fields['Amount'] | Should -Be 12.5d
            $byRow[3].Fields['Amount'] | Should -Be 0.1d
            $byRow[2].Fields['Done'] | Should -BeTrue
            $byRow[3].Fields['Done'] | Should -BeFalse
            $byRow[2].Fields['Code'] | Should -BeExactly '0042'
        }

        It 'maps date-formatted cells to date-times, not serial numbers' {
            $byRow[2].Fields['Due'] | Should -BeOfType ([datetime])
            $byRow[2].Fields['Due'] | Should -Be ([datetime] '2024-03-01')
            $byRow[3].Fields['Due'] | Should -Be ([datetime] '2024-03-01')
            $byRow[17].Fields['Due'] | Should -Be ([datetime] '2024-12-24 18:30')
            $byRow[17].Fields['Due'].Kind | Should -Be 'Unspecified'
        }

        It 'gives a read issue naming the field and the error value for an error cell' {
            $byRow[9].Issues.Count | Should -Be 1
            $byRow[9].Issues[0].Code | Should -Be 'read-excel-error'
            $byRow[9].Issues[0].Field | Should -Be 'Amount'
            $byRow[9].Issues[0].Message | Should -BeLike '*#DIV/0!*'
            $byRow[9].Fields['Amount'] | Should -BeNullOrEmpty
        }

        It 'gives a read issue for a formula without a cached result' {
            $byRow[10].Issues[0].Code | Should -Be 'read-formula-without-result'
            $byRow[10].Issues[0].Field | Should -Be 'Calc'
        }

        It 'locates records by worksheet and row' {
            $byRow[17].Locator.Display | Should -Be 'cells.xlsx, worksheet Import, row 17'
            $byRow[17].Locator.Parts.worksheet | Should -Be 'Import'
            $byRow[17].Locator.Source | Should -Be 'cells.xlsx'
        }

        It 'delivers the empty rows between data rows as empty records' {
            $records.Count | Should -Be 16
            $statistic = InModuleScope SPListImport -Parameters @{ R = $records } { Get-SourceReadStatistic -Record $R }
            $statistic.Read | Should -Be 16
            $statistic.Empty | Should -Be 11
            $statistic.WithIssues | Should -Be 2
            $statistic.Candidates | Should -Be 3
        }
    }

    Context 'header row' {
        It 'uses the first non-empty row after leading empty rows' {
            $path = Join-Path $TestDrive 'leading.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A3' = 'Title'; 'B3' = 'Amount'; 'A4' = 'Alpha'; 'B4' = 1 } }) | Out-Null
            $records = Read-Xlsx $path
            @($records[0].Fields.Keys) | Should -Be @('Title', 'Amount')
            $records[0].Locator.Parts.row | Should -Be 4
        }

        It 'uses an explicit header row below a title row' {
            $path = Join-Path $TestDrive 'title.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A1' = 'Project report'; 'A3' = 'Title'; 'B3' = 'Amount'; 'A4' = 'Alpha'; 'B4' = 2 } }) | Out-Null
            $records = Read-Xlsx $path -Options @{ headerRow = 3 }
            @($records[0].Fields.Keys) | Should -Be @('Title', 'Amount')
            $records.Count | Should -Be 1
            $records[0].Locator.Parts.row | Should -Be 4
        }

        It 'accepts numeric headers such as years' {
            $path = Join-Path $TestDrive 'years.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A1' = 'Title'; 'B1' = 2024; 'A2' = 'Alpha'; 'B2' = 5 } }) | Out-Null
            @((Read-Xlsx $path)[0].Fields.Keys) | Should -Be @('Title', '2024')
        }

        It 'fails on data under an empty header and names column D' {
            $path = Join-Path $TestDrive 'emptyheader.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A1' = 'Title'; 'B1' = 'B'; 'C1' = 'C'; 'A2' = 'x'; 'D5' = 'stray' } }) | Out-Null
            { Read-Xlsx $path } | Should -Throw -ErrorId 'SPListImport.DataUnderEmptyHeader' -ExpectedMessage '*Column D*row 5*'
        }

        It 'ignores an empty column without a header' {
            $path = Join-Path $TestDrive 'gap.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A1' = 'Title'; 'C1' = 'Amount'; 'A2' = 'x'; 'C2' = 1 } }) | Out-Null
            @((Read-Xlsx $path)[0].Fields.Keys) | Should -Be @('Title', 'Amount')
        }

        It 'fails on duplicate headers' {
            $path = Join-Path $TestDrive 'dup.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{ 'A1' = 'Title'; 'B1' = 'Owner'; 'C1' = 'title '; 'A2' = 'x' } }) | Out-Null
            { Read-Xlsx $path } | Should -Throw -ErrorId 'SPListImport.DuplicateFieldName'
        }

        It 'fails on an empty worksheet' {
            $path = Join-Path $TestDrive 'empty.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = @{} }) | Out-Null
            { Read-Xlsx $path } | Should -Throw -ErrorId 'SPListImport.HeaderNotFound'
        }
    }

    Context 'trailing formatted rows' {
        It 'does not count formatted rows after the data as empty records' {
            $path = Join-Path $TestDrive 'formatted.xlsx'
            $spec = @{ 'A1' = 'Title' }
            foreach ($row in 2..10) { $spec["A$row"] = "Item $row" }
            $spec['A5000'] = @{ Bold = $true }
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'S'; Cells = $spec }) | Out-Null

            $records = Read-Xlsx $path
            $records.Count | Should -Be 9
            ($records | Where-Object { $_.Fields['Title'] -eq $null }).Count | Should -Be 0
        }
    }

    Context 'registry' {
        It 'resolves .xlsx to the XLSX adapter' {
            InModuleScope SPListImport { Resolve-ImportSourceFormat -Path 'Projects.XLSX' } | Should -Be 'xlsx'
            InModuleScope SPListImport { (Get-ImportSourceAdapter -Format 'xlsx').ReadCommand } | Should -Be 'Read-XlsxSource'
        }

        It 'returns the source info: field names, worksheet and header row' {
            $path = Join-Path $TestDrive 'info.xlsx'
            New-XlsxFixture -Path $path -Worksheet @(@{ Name = 'Import'; Cells = @{ 'A2' = 'Title'; 'B2' = 'Amount'; 'A3' = 'x' } }) | Out-Null
            $info = InModuleScope SPListImport -Parameters @{ P = $path } { Get-ImportSourceInfo -Path $P -Format 'xlsx' }
            $info.FieldNames | Should -Be @('Title', 'Amount')
            $info.Details.worksheet | Should -Be 'Import'
            $info.Details.headerRow | Should -Be 2
        }
    }
}
