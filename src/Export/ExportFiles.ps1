# List export: writing the file (design D10). All rows are formatted before
# this runs. The file is written to a temporary file in the target
# directory and then moved to the target, so a failed export leaves no
# partial file and an existing file is never truncated.
#
# Loop variables never reuse a parameter's name: PowerShell variable names
# are case-insensitive, so foreach ($column in $Column) would overwrite
# the parameter.

function Join-ExportCellValue {
    # The CSV/XLSX form of an export value: lists joined with the
    # delimiter (export-delimiter-in-value when an item contains it).
    [CmdletBinding()]
    param(
        [AllowNull()] $Value,
        [Parameter(Mandatory)] $Column,
        [AllowNull()] $ItemId,
        [Parameter(Mandatory)] [string] $Delimiter,
        [Parameter(Mandatory)] $Settings
    )
    if ($null -eq $Value) { return $null }
    if ($Value -isnot [array]) { return $Value }
    $texts = @($Value | ForEach-Object { ConvertTo-ImportInvariantText $_ })
    if ($texts | Where-Object { $_.Contains($Delimiter) }) {
        Add-ExportWarning -Settings $Settings -Code 'export-delimiter-in-value' -Field $Column.Field -ItemId $ItemId `
            -Message ("A value in the field '$($Column.Field.InternalName)' contains the multi-value delimiter '$Delimiter'. " +
            'It was written unchanged; the importer would split it. Choose another delimiter with -MultiValueDelimiter.')
    }
    $texts -join $Delimiter
}

function ConvertTo-ExportCsvText {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [object[]] $Column, [AllowEmptyCollection()] [object[]] $Row, [string] $Delimiter, $Settings)
    $rows = @(foreach ($exportRow in $Row) {
            $line = [ordered]@{}
            foreach ($entry in $Column) {
                $value = Join-ExportCellValue -Value $exportRow.Values[$entry.Header] -Column $entry -ItemId $exportRow.Id -Delimiter $Delimiter -Settings $Settings
                $line[$entry.Header] = if ($null -eq $value) { '' } else { ConvertTo-ImportInvariantText $value }
            }
            [pscustomobject] $line
        })
    ConvertTo-ImportCsvText -Columns @($Column.Header) -Rows $rows
}

function Write-ExportXlsxPackage {
    # One worksheet 'Items': a bold header row, typed cells (numbers and
    # booleans as such, dates and everything else as text, never formulas).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [object[]] $Column,
        [AllowEmptyCollection()] [object[]] $Row,
        [string] $Delimiter,
        $Settings
    )
    $package = [OfficeOpenXml.ExcelPackage]::new()
    try {
        $sheet = $package.Workbook.Worksheets.Add('Items')
        for ($c = 0; $c -lt $Column.Count; $c++) {
            $cell = $sheet.Cells[[OfficeOpenXml.ExcelCellBase]::GetAddress(1, $c + 1)]
            $cell.Value = $Column[$c].Header
            $cell.Style.Font.Bold = $true
        }
        $rowIndex = 2
        foreach ($exportRow in $Row) {
            for ($c = 0; $c -lt $Column.Count; $c++) {
                $entry = $Column[$c]
                $value = Join-ExportCellValue -Value $exportRow.Values[$entry.Header] -Column $entry -ItemId $exportRow.Id -Delimiter $Delimiter -Settings $Settings
                if ($null -eq $value) { continue }
                $cell = $sheet.Cells[[OfficeOpenXml.ExcelCellBase]::GetAddress($rowIndex, $c + 1)]
                $cell.Value = if ($value -is [bool]) { $value }
                elseif ($value -is [decimal] -or $value -is [long] -or $value -is [int] -or $value -is [double]) { [double] $value }
                else { [string] $value }
            }
            $rowIndex++
        }
        $sheet.View.FreezePanes(2, 1)
        $package.SaveAs([System.IO.FileInfo]::new($Path))
    } finally {
        $package.Dispose()
    }
}

function ConvertTo-ExportJsonText {
    # A root array with one object per item: numbers and booleans as JSON
    # values, lists as arrays, empty values as null.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [object[]] $Column, [AllowEmptyCollection()] [object[]] $Row)
    if ($Row.Count -eq 0) { return '[]' }
    $objects = [System.Collections.Generic.List[object]]::new()
    foreach ($exportRow in $Row) {
        $object = [ordered]@{}
        foreach ($entry in $Column) {
            $value = $exportRow.Values[$entry.Header]
            $object[$entry.Header] = if ($value -is [array]) { , @($value) } else { $value }
        }
        $objects.Add($object)
    }
    ConvertTo-Json -InputObject $objects.ToArray() -Depth 4
}

function Write-ExportFile {
    <#
    .SYNOPSIS
        Writes the export file through a temporary file in the target
        directory, then moves it to the target (replacing it only with
        -Force). The temporary file is removed when anything fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [ValidateSet('csv', 'xlsx', 'json')] [string] $Format,
        [Parameter(Mandatory)] [object[]] $Column,
        [AllowEmptyCollection()] [object[]] $Row = @(),
        [Parameter(Mandatory)] $Settings,
        [Parameter(Mandatory)] [string] $MultiValueDelimiter,
        [switch] $Force
    )
    $directory = [System.IO.Path]::GetDirectoryName($Path)
    $name = [System.IO.Path]::GetFileName($Path)
    $temporary = Join-Path $directory "$name.$([System.Security.Cryptography.RandomNumberGenerator]::GetHexString(8, $true)).tmp"
    try {
        switch ($Format) {
            'csv' {
                $text = ConvertTo-ExportCsvText -Column $Column -Row $Row -Delimiter $MultiValueDelimiter -Settings $Settings
                [System.IO.File]::WriteAllText($temporary, $text, [System.Text.UTF8Encoding]::new($true))
            }
            'xlsx' {
                Write-ExportXlsxPackage -Path $temporary -Column $Column -Row $Row -Delimiter $MultiValueDelimiter -Settings $Settings
            }
            'json' {
                [System.IO.File]::WriteAllText($temporary, (ConvertTo-ExportJsonText -Column $Column -Row $Row), [System.Text.UTF8Encoding]::new($false))
            }
        }
        try {
            [System.IO.File]::Move($temporary, $Path, [bool] $Force)
        } catch [System.IO.IOException] {
            throw (New-ImportError -Name 'ExportFileExists' -Category ResourceExists -TargetObject $Path -InnerException $_.Exception `
                    -Message "The export file '$Path' could not be written: $($_.Exception.Message) Use -Force to replace an existing file.")
        }
    } finally {
        if ([System.IO.File]::Exists($temporary)) { [System.IO.File]::Delete($temporary) }
    }
}
