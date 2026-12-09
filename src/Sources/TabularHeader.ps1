# Shared header handling for tabular sources (tabular-sources; change
# add-tabular-source-adapters, task 1.1). Used by the XLSX and CSV/TSV adapters.

function Test-TabularCellEmpty {
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] [object] $Value)

    if ($null -eq $Value) { return $true }
    if ($Value -is [string]) { return [string]::IsNullOrWhiteSpace($Value) }
    $false
}

function Test-TabularRowEmpty {
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] [AllowEmptyCollection()] [object[]] $Cell)

    foreach ($value in $Cell) {
        if (-not (Test-TabularCellEmpty -Value $value)) { return $false }
    }
    $true
}

function Get-TabularFieldLayout {
    <#
    .SYNOPSIS
        Builds the field layout from the header cells: the named columns (in
        order) and the columns with an empty header. Fails on duplicate names.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]] $HeaderCell,

        # File name for error messages.
        [Parameter(Mandatory)]
        [string] $Source
    )

    $names = foreach ($value in $HeaderCell) {
        if ($null -eq $value) { '' }
        elseif ($value -is [double] -or $value -is [decimal]) { ([decimal] $value).ToString([cultureinfo]::InvariantCulture) }
        elseif ($value -is [datetime]) { $value.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) }
        else { ([string] $value).TrimStart([char] 0xFEFF) }
    }
    $trimmed = @(Assert-UniqueSourceFieldName -Name @($names) -Source $Source)

    $fields = [System.Collections.Generic.List[object]]::new()
    $emptyHeaderIndex = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -lt $trimmed.Count; $i++) {
        if ($trimmed[$i]) {
            $fields.Add([pscustomobject]@{ Index = $i; Name = $trimmed[$i] })
        } else {
            $emptyHeaderIndex.Add($i)
        }
    }

    [pscustomobject]@{
        Fields           = $fields
        EmptyHeaderIndex = $emptyHeaderIndex
        ColumnCount      = $trimmed.Count
    }
}

function Assert-TabularEmptyHeaderColumn {
    <#
    .SYNOPSIS
        Fails if a column without a header holds a value in this row
        (tabular-sources: "Columns without header").
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $Layout,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [AllowNull()] [object[]] $Cell,
        [Parameter(Mandatory)] [string] $Source,
        # Turns a 0-based column index into the label users see (D, or column 4).
        [Parameter(Mandatory)] [scriptblock] $ColumnLabel,
        [Parameter(Mandatory)] [string] $Position
    )

    foreach ($index in $Layout.EmptyHeaderIndex) {
        if ($index -lt $Cell.Count -and -not (Test-TabularCellEmpty -Value $Cell[$index])) {
            $label = & $ColumnLabel $index
            throw (New-ImportError -Name 'DataUnderEmptyHeader' -Category InvalidData -TargetObject $Source `
                    -Message "Column $label in '$Source' has no header but contains a value ($Position). Add a header or remove the values.")
        }
    }
}

function New-TabularHeaderNotFoundError {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [Parameter(Mandatory)] [string] $Source,
        [int] $HeaderRow,
        [string] $Unit = 'row'
    )

    $message = if ($HeaderRow) {
        "The header $Unit $HeaderRow in '$Source' does not exist or is empty."
    } else {
        "'$Source' contains no header $Unit (no $Unit with a non-empty cell)."
    }
    New-ImportError -Name 'HeaderNotFound' -Category InvalidData -TargetObject $Source -Message $message
}
