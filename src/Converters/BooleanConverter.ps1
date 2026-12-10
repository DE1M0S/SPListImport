# Boolean converter (value-conversion D4): a fixed, culture-independent word list.

$script:BooleanWords = @{
    'true' = $true; 'yes' = $true; '1' = $true; 'ja' = $true
    'false' = $false; 'no' = $false; '0' = $false; 'nein' = $false
}

function ConvertTo-BooleanFieldValue {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Settings',
        Justification = 'Part of the converter contract (value-conversion D1).')]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    if ($Value -is [bool]) { return New-ImportConversionResult -Value $Value }
    $key = $null
    if ($Value -is [decimal] -or $Value -is [double] -or $Value -is [int] -or $Value -is [long]) {
        if ($Value -eq 1) { $key = '1' } elseif ($Value -eq 0) { $key = '0' }
    } elseif ($Value -is [string]) {
        $key = $Value.Trim().ToLowerInvariant()
    }
    if ($null -ne $key -and $script:BooleanWords.ContainsKey($key)) {
        return New-ImportConversionResult -Value $script:BooleanWords[$key]
    }
    New-ImportConversionResult -Value $null -Issues @(
        New-ImportConversionIssue -Severity Error -Code 'boolean-invalid' -Field $Field -Value $Value `
            -Message ("The value for the yes/no field '$($Field.InternalName)' is not one of true, false, yes, no, 1, 0, ja, nein."))
}
