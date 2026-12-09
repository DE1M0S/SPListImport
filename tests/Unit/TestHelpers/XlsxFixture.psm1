# Pester helper: generates XLSX fixtures at test time (design D5 of
# add-tabular-source-adapters). No binary fixtures are committed.
#
#   New-XlsxFixture -Path $file -Worksheet @(
#       @{ Name = 'Import'; Cells = @{ 'A1' = 'Title'; 'B2' = @{ Date = '2024-03-01' } } }
#   )
#
# Cell specs (keyed by A1 address):
#   'text' / 12.5 / $true           plain values (strings are kept as text)
#   @{ Date = '2024-03-01'; Format = 'yyyy-mm-dd' }   a date with a number format
#   @{ Number = 45352; Format = 'dd.mm.yyyy' }        a number with a number format
#   @{ Error = '#DIV/0!' }          an Excel error cell (patched into the sheet XML,
#                                   because EPPlus 4.5 cannot write error cells)
#   @{ Formula = 'A2&"x"' }         a formula without a cached result
#   @{ Bold = $true }               formatting only, no value
# Do not use -AutoSize anywhere: it needs libgdiplus on Linux.

function New-XlsxFixture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [object[]] $Worksheet,
        [switch] $Date1904
    )

    $package = [OfficeOpenXml.ExcelPackage]::new([System.IO.FileInfo] $Path)
    $errors = @{}
    try {
        if ($Date1904) { $package.Workbook.Date1904 = $true }
        $sheetIndex = 0
        foreach ($spec in $Worksheet) {
            $sheetIndex++
            $sheet = $package.Workbook.Worksheets.Add($spec.Name)
            foreach ($address in $spec.Cells.Keys) {
                $cellSpec = $spec.Cells[$address]
                $cell = $sheet.Cells[$address]
                if ($cellSpec -is [System.Collections.IDictionary]) {
                    if ($cellSpec.Contains('Date')) {
                        $cell.Value = [datetime] $cellSpec.Date
                        $cell.Style.Numberformat.Format = if ($cellSpec.Format) { $cellSpec.Format } else { 'yyyy-mm-dd' }
                    } elseif ($cellSpec.Contains('Number')) {
                        $cell.Value = [double] $cellSpec.Number
                        if ($cellSpec.Format) { $cell.Style.Numberformat.Format = $cellSpec.Format }
                    } elseif ($cellSpec.Contains('Error')) {
                        $cell.Value = "__ERROR_$address"
                        $errors["$sheetIndex|$address"] = $cellSpec.Error
                    } elseif ($cellSpec.Contains('Formula')) {
                        $cell.Formula = $cellSpec.Formula
                    } elseif ($cellSpec.Contains('Bold')) {
                        $cell.Style.Font.Bold = $true
                    }
                } else {
                    $cell.Value = $cellSpec
                }
            }
        }
        $package.Save()
    } finally {
        $package.Dispose()
    }

    if ($errors.Count) { Set-XlsxFixtureErrorCell -Path $Path -ErrorCell $errors }
    Get-Item $Path
}

function Set-XlsxFixtureErrorCell {
    # Rewrites placeholder string cells as real error cells: <c r="A1" t="e"><v>#DIV/0!</v></c>.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([string] $Path, [hashtable] $ErrorCell)

    Add-Type -AssemblyName System.IO.Compression
    $zip = [System.IO.Compression.ZipFile]::Open($Path, 'Update')
    try {
        $bySheet = $ErrorCell.Keys | Group-Object { $_.Split('|')[0] }
        foreach ($group in $bySheet) {
            $entryName = "xl/worksheets/sheet$($group.Name).xml"
            $entry = $zip.GetEntry($entryName)
            $reader = [System.IO.StreamReader]::new($entry.Open())
            $xml = $reader.ReadToEnd()
            $reader.Dispose()
            foreach ($key in $group.Group) {
                $address = $key.Split('|')[1]
                $xml = $xml -replace "<c r=""$address""[^>]*>.*?</c>", "<c r=""$address"" t=""e""><v>$($ErrorCell[$key])</v></c>"
            }
            $entry.Delete()
            $writer = [System.IO.StreamWriter]::new($zip.CreateEntry($entryName).Open())
            $writer.Write($xml)
            $writer.Dispose()
        }
    } finally {
        $zip.Dispose()
    }
}

Export-ModuleMember -Function New-XlsxFixture
