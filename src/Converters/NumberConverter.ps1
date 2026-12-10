# Number, Integer and Currency converter (value-conversion D3).

function ConvertFrom-ImportNumberText {
    <#
    .SYNOPSIS
        Strict, culture-aware number parsing. Returns the decimal, or $null.
    .DESCRIPTION
        Accepts an optional sign, digits with the culture's decimal separator,
        and the culture's group separator only between correct groups of three
        digits, so that '1,5' under the invariant culture is rejected instead
        of becoming 15. -AllowCurrency also accepts the culture's currency
        symbol before or after the number; -AllowPercent accepts a trailing
        percent sign and divides by 100.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] [System.Globalization.CultureInfo] $Culture,
        [switch] $AllowCurrency,
        [switch] $AllowPercent
    )

    $format = $Culture.NumberFormat
    $space = '[\s\u00A0\u202F]'
    $text = $Text.Trim()

    $percent = $false
    if ($AllowPercent -and $text.EndsWith($format.PercentSymbol)) {
        $percent = $true
        $text = $text.Substring(0, $text.Length - $format.PercentSymbol.Length).TrimEnd()
    }
    if ($AllowCurrency -and $format.CurrencySymbol) {
        $symbol = [regex]::Escape($format.CurrencySymbol)
        $text = [regex]::Replace($text, "^$symbol$space*|$space*$symbol$", '')
    }

    $negative = $false
    if ($text.StartsWith($format.NegativeSign)) { $negative = $true; $text = $text.Substring($format.NegativeSign.Length) }
    elseif ($text.StartsWith($format.PositiveSign)) { $text = $text.Substring($format.PositiveSign.Length) }

    $decimalSeparator = [regex]::Escape($format.NumberDecimalSeparator)
    $groupSeparator = if ($format.NumberGroupSeparator -match "^$space$") { $space } else { [regex]::Escape($format.NumberGroupSeparator) }
    $pattern = "^(?<int>\d+|\d{1,3}(?:$groupSeparator\d{3})+)?(?:$decimalSeparator(?<frac>\d+))?$"
    $match = [regex]::Match($text, $pattern)
    if (-not $match.Success -or -not ($match.Groups['int'].Success -or $match.Groups['frac'].Success)) { return $null }

    $digits = [regex]::Replace($match.Groups['int'].Value, '\D', '')
    if (-not $digits) { $digits = '0' }
    if ($match.Groups['frac'].Success) { $digits += '.' + $match.Groups['frac'].Value }
    $number = [decimal]::Zero
    if (-not [decimal]::TryParse($digits, [System.Globalization.NumberStyles]::AllowDecimalPoint,
            [System.Globalization.CultureInfo]::InvariantCulture, [ref] $number)) { return $null }
    if ($negative) { $number = -$number }
    if ($percent) { $number = $number / 100 }
    $number
}

function ConvertTo-NumberFieldValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $name = $Field.InternalName
    $number = $null
    if ($Value -is [decimal] -or $Value -is [double] -or $Value -is [int] -or $Value -is [long]) {
        $number = [decimal] $Value
    } elseif ($Value -is [string]) {
        $percentField = $Field.PSObject.Properties['ShowAsPercentage']
        $number = ConvertFrom-ImportNumberText -Text $Value -Culture $Settings.Culture `
            -AllowCurrency:($Field.Type -eq 'Currency') -AllowPercent:([bool] ($percentField -and $percentField.Value))
    }
    if ($null -eq $number) {
        $cultureName = if ($Settings.Culture.Name) { $Settings.Culture.Name } else { 'invariant' }
        return New-ImportConversionResult -Value $null -Issues @(
            New-ImportConversionIssue -Severity Error -Code 'number-invalid' -Field $Field -Value $Value `
                -Message "The value for the number field '$name' is not a number in the notation of the culture '$cultureName'.")
    }

    if ($Field.Type -eq 'Integer') {
        if ($number -ne [decimal]::Truncate($number)) {
            return New-ImportConversionResult -Value $null -Issues @(
                New-ImportConversionIssue -Severity Error -Code 'number-not-integer' -Field $Field -Value $Value `
                    -Message "The integer field '$name' accepts whole numbers only.")
        }
        if ($number -lt [int]::MinValue -or $number -gt [int]::MaxValue) {
            return New-ImportConversionResult -Value $null -Issues @(
                New-ImportConversionIssue -Severity Error -Code 'number-invalid' -Field $Field -Value $Value `
                    -Message "The value for the integer field '$name' is outside the 32-bit integer range.")
        }
        return New-ImportConversionResult -Value ([int] $number)
    }

    # SharePoint stores numbers as double: 15 significant digits (D3).
    $rounded = [System.Convert]::ToDecimal([double] $number)
    $issues = @()
    if ($rounded -ne $number) {
        $issues = @(New-ImportConversionIssue -Severity Warning -Code 'number-precision-lost' -Field $Field -Value $Value `
                -Message "The number for the field '$name' has more than 15 significant digits and was rounded.")
    }
    New-ImportConversionResult -Value ([double] $rounded) -Issues $issues
}
