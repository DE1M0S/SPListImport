# XLSX source adapter (tabular-sources; change add-tabular-source-adapters).
#
# Reads the worksheet cell by cell through the EPPlus API bundled with
# ImportExcel (design D1), so every record keeps its real worksheet row and
# error cells are visible. The file is opened read-only and shared, and is
# never saved.
#
# EPPlus 4.5 returns date cells as numbers (OLE automation dates); a numeric
# cell is a date-time when its number format is a date or time format.

# Built-in number format IDs that are dates or times (ECMA-376, 18.8.30).
$script:ExcelDateFormatId = @(14..22) + @(27..36) + @(45..47) + @(50..58)

function Test-ExcelDateNumberFormat {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()] [AllowEmptyString()] [string] $Format,
        [int] $FormatId
    )

    if ($FormatId -in $script:ExcelDateFormatId) { return $true }
    if (-not $Format -or $Format -eq 'General') { return $false }

    # Elapsed-time formats ([h]:mm) are durations, not dates.
    if ($Format -match '\[(h+|m+|s+)\]') { return $false }
    # Ignore quoted text, escaped characters and [color]/[locale] sections.
    $stripped = $Format -replace '"[^"]*"', '' -replace '\\.', '' -replace '\[[^\]]*\]', ''
    # Only the first section (positive numbers) decides.
    $stripped = $stripped.Split(';')[0]
    $stripped -match '[dDyYhHsS]' -or ($stripped -match '[mM]' -and $stripped -notmatch '[0#?]')
}

function Get-XlsxCellValue {
    <#
    .SYNOPSIS
        Returns @{ Value; Code; Message } for one cell (design D1).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Cell,
        [bool] $Date1904
    )

    $value = $Cell.Value
    if ($value -is [OfficeOpenXml.ExcelErrorValue]) {
        return [pscustomobject]@{ Value = $null; Code = 'read-excel-error'; Message = "The cell contains the Excel error $value." }
    }
    if ($null -eq $value) {
        if ($Cell.Formula) {
            return [pscustomobject]@{
                Value   = $null
                Code    = 'read-formula-without-result'
                Message = 'The cell has a formula without a stored result. Open and save the file in Excel.'
            }
        }
        return [pscustomobject]@{ Value = $null; Code = $null; Message = $null }
    }
    if ($value -is [double] -and (Test-ExcelDateNumberFormat -Format $Cell.Style.Numberformat.Format -FormatId $Cell.Style.Numberformat.NumFmtID)) {
        try {
            $date = [datetime]::FromOADate($value)
            if ($Date1904) { $date = $date.AddDays(1462) }
            return [pscustomobject]@{ Value = [datetime]::SpecifyKind($date, 'Unspecified'); Code = $null; Message = $null }
        } catch {
            return [pscustomobject]@{ Value = $null; Code = 'read-date-out-of-range'; Message = 'The date is outside the supported range.' }
        }
    }
    [pscustomobject]@{ Value = $value; Code = $null; Message = $null }
}

$script:XlsxSniffLimit = 64MB

function Get-XlsxUnreadableReason {
    <#
    .SYNOPSIS
        Explains why a file named .xlsx could not be opened, from its first
        bytes: an encrypted workbook (password, sensitivity label or rights
        management: an OLE compound file with an EncryptedPackage stream), an
        Excel 97-2003 workbook, an HTML or XML file, or a damaged or Strict
        Open XML package. Returns one sentence without the file name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [System.Exception] $Exception)
    $base = $Exception.GetBaseException()
    $detail = "$($base.GetType().Name): $($base.Message)"
    try {
        $info = Get-Item -LiteralPath $Path
        if ($info.Length -eq 0) { return 'The file is empty.' }
        $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            $length = [int] [Math]::Min($info.Length, $script:XlsxSniffLimit)
            $bytes = [byte[]]::new($length)
            $read = 0
            while ($read -lt $length) {
                $n = $stream.Read($bytes, $read, $length - $read)
                if ($n -le 0) { break }
                $read += $n
            }
        } finally { $stream.Dispose() }
    } catch {
        return "It could not be opened for reading ($detail)."
    }

    $ole = [byte[]] (0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1)
    if ($read -ge 8 -and [System.Linq.Enumerable]::SequenceEqual([byte[]] $bytes[0..7], $ole)) {
        $text = [System.Text.Encoding]::Unicode.GetString($bytes, 0, $read - ($read % 2))
        if ($text.Contains('EncryptedPackage')) {
            return 'It is an encrypted workbook (a password, a sensitivity label or rights management protects it). Remove the protection, or save an unprotected copy as Excel Workbook (*.xlsx) or as CSV.'
        }
        return "It is an Excel 97-2003 workbook (.xls), not an XLSX file. Save it in Excel as 'Excel Workbook (*.xlsx)'."
    }
    if ($read -ge 4 -and $bytes[0] -eq 0x50 -and $bytes[1] -eq 0x4B) {
        return "The workbook package cannot be read ($detail). If it was saved as 'Strict Open XML Spreadsheet', save it as 'Excel Workbook (*.xlsx)'."
    }
    $head = [System.Text.Encoding]::UTF8.GetString($bytes, 0, [Math]::Min($read, 512)).TrimStart([char] 0xFEFF, ' ', "`t", "`r", "`n")
    if ($head.StartsWith('<')) {
        return "It is an HTML or XML file, not an XLSX workbook (for example a saved web query or an 'XML Spreadsheet 2003'). Save it in Excel as 'Excel Workbook (*.xlsx)'."
    }
    "It is not an XLSX workbook ($detail)."
}

function Open-XlsxWorksheet {
    <#
    .SYNOPSIS
        Opens the workbook read-only and returns @{ Package; Stream; Worksheet; Names }.
        The caller disposes Package and Stream.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [AllowNull()] [AllowEmptyString()] [string] $Worksheet
    )

    $source = Split-Path -Leaf $Path
    if (-not ('OfficeOpenXml.ExcelPackage' -as [type])) {
        throw (New-ImportError -Name 'DependencyMissing' -Category NotInstalled -TargetObject $source `
                -Message "Reading '$source' needs the module ImportExcel 7.8.10, which is not loaded. Import SPListImport through its manifest (SPListImport.psd1), or install ImportExcel with 'Install-Module ImportExcel -RequiredVersion 7.8.10 -Scope CurrentUser'.")
    }
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $package = [OfficeOpenXml.ExcelPackage]::new($stream)
        $sheets = @($package.Workbook.Worksheets)
    } catch {
        $stream.Dispose()
        $exception = $_.Exception
        Write-Verbose "'$source' cannot be opened as an XLSX workbook: $($exception.ToString())"
        $reason = Get-XlsxUnreadableReason -Path $Path -Exception $exception
        throw (New-ImportError -Name 'SourceUnreadable' -Category InvalidData -TargetObject $source `
                -InnerException $exception -Message "'$source' cannot be read as an XLSX workbook. $reason")
    }

    $names = @($sheets | ForEach-Object { $_.Name })
    $sheet = if ($Worksheet) { $sheets | Where-Object Name -EQ $Worksheet | Select-Object -First 1 } else { $sheets | Select-Object -First 1 }
    if (-not $sheet) {
        $package.Dispose()
        $stream.Dispose()
        $message = if ($Worksheet) {
            "The worksheet '$Worksheet' does not exist in '$source'. Existing worksheets: $($names -join ', ')."
        } else {
            "'$source' contains no worksheet."
        }
        throw (New-ImportError -Name 'WorksheetNotFound' -Category ObjectNotFound -TargetObject $source -Message $message)
    }

    [pscustomobject]@{ Package = $package; Stream = $stream; Worksheet = $sheet; Names = $names }
}

function Read-XlsxWorkbook {
    <#
    .SYNOPSIS
        Shared XLSX implementation. With -HeaderOnly it returns the source info;
        otherwise it emits one record per data row (empty rows between data rows
        included, trailing empty or merely formatted rows not).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [System.Collections.IDictionary] $Options = @{},
        [switch] $HeaderOnly
    )

    $source = Split-Path -Leaf $Path
    $headerRowOption = if ($Options['headerRow']) { [int] $Options['headerRow'] } else { 0 }
    $opened = Open-XlsxWorksheet -Path $Path -Worksheet $Options['worksheet']
    try {
        $sheet = $opened.Worksheet
        $date1904 = [bool] $opened.Package.Workbook.Date1904
        $dimension = $sheet.Dimension
        if ($null -eq $dimension) { throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRowOption) }

        $firstColumn = $dimension.Start.Column
        $lastColumn = $dimension.End.Column
        $firstRow = $dimension.Start.Row
        $lastRow = $dimension.End.Row
        $columnLabel = { param($index) [OfficeOpenXml.ExcelCellAddress]::GetColumnLetter($firstColumn + $index) }.GetNewClosure()

        $readRow = {
            param($row)
            , @(for ($column = $firstColumn; $column -le $lastColumn; $column++) {
                    Get-XlsxCellValue -Cell $sheet.Cells[$row, $column] -Date1904 $date1904
                })
        }
        $isEmpty = {
            param($cells)
            foreach ($cell in $cells) {
                if ($cell.Code -or -not (Test-TabularCellEmpty -Value $cell.Value)) { return $false }
            }
            $true
        }

        # Header row: the option, or the first row with a non-empty cell (design D4).
        $headerRow = 0
        if ($headerRowOption) {
            if ($headerRowOption -ge $firstRow -and $headerRowOption -le $lastRow -and -not (& $isEmpty (& $readRow $headerRowOption))) {
                $headerRow = $headerRowOption
            }
        } else {
            for ($row = $firstRow; $row -le $lastRow; $row++) {
                if (-not (& $isEmpty (& $readRow $row))) { $headerRow = $row; break }
            }
        }
        if (-not $headerRow) { throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRowOption) }

        $headerCells = & $readRow $headerRow
        $headerValues = [object[]]::new($headerCells.Count)
        for ($i = 0; $i -lt $headerCells.Count; $i++) { $headerValues[$i] = $headerCells[$i].Value }
        $layout = Get-TabularFieldLayout -HeaderCell $headerValues -Source $source

        if ($HeaderOnly) {
            return [pscustomobject]@{
                FieldNames = [string[]] @($layout.Fields.Name)
                Details    = [ordered]@{ worksheet = $sheet.Name; headerRow = $headerRow; worksheets = $opened.Names }
            }
        }

        # The last row with any value; rows after it are only formatted (design risk).
        $lastDataRow = $headerRow
        for ($row = $lastRow; $row -gt $headerRow; $row--) {
            if (-not (& $isEmpty (& $readRow $row))) { $lastDataRow = $row; break }
        }

        for ($row = $headerRow + 1; $row -le $lastDataRow; $row++) {
            $cells = & $readRow $row
            $record = New-SourceRecord -Source $source -Display "$source, worksheet $($sheet.Name), row $row" `
                -Parts ([ordered]@{ worksheet = $sheet.Name; row = $row })

            if (-not (& $isEmpty $cells)) {
                $rowValues = [object[]]::new($cells.Count)
                for ($i = 0; $i -lt $cells.Count; $i++) { $rowValues[$i] = if ($cells[$i].Code) { '#' } else { $cells[$i].Value } }
                Assert-TabularEmptyHeaderColumn -Layout $layout -Cell $rowValues `
                    -Source $source -ColumnLabel $columnLabel -Position "row $row"
            }
            foreach ($field in $layout.Fields) {
                $cell = $cells[$field.Index]
                if ($cell.Code) {
                    Add-SourceRecordIssue -Record $record -Field $field.Name -Code $cell.Code -Message $cell.Message
                    $record.Fields[$field.Name] = $null
                } else {
                    Set-SourceRecordField -Record $record -Name $field.Name -RawValue $cell.Value
                }
            }
            $record
        }
    } finally {
        $opened.Package.Dispose()
        $opened.Stream.Dispose()
    }
}

function Get-XlsxSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-XlsxWorkbook -Path $Path -Options $Options -HeaderOnly
}

function Read-XlsxSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-XlsxWorkbook -Path $Path -Options $Options
}
