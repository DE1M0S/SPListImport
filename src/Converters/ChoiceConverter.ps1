# Choice and MultiChoice converter (value-conversion D7).

function ConvertTo-ChoiceFieldValue {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Settings',
        Justification = 'Part of the converter contract (value-conversion D1).')]
    param(
        # A scalar for Choice; an array of items for MultiChoice.
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $name = $Field.InternalName
    $choices = @($Field.Choices | Where-Object { $null -ne $_ })
    $fillIn = [bool] ($Field.PSObject.Properties['FillInChoice'] -and $Field.FillInChoice)
    $multi = $Field.Type -eq 'MultiChoice'

    $issues = [System.Collections.Generic.List[object]]::new()
    $output = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $invalid = $false
    foreach ($item in @($Value)) {
        $text = (ConvertTo-ImportInvariantText $item).Trim()
        $match = $choices | Where-Object { [string]::Equals($_.Trim(), $text, [System.StringComparison]::OrdinalIgnoreCase) } |
            Select-Object -First 1
        if ($null -ne $match) {
            $text = $match
        } elseif ($fillIn) {
            $issues.Add((New-ImportConversionIssue -Severity Warning -Code 'choice-fill-in' -Field $Field -Value $item `
                        -Message "A value for the choice field '$name' is not one of its choices and is written as a fill-in value."))
        } else {
            $invalid = $true
            $issues.Add((New-ImportConversionIssue -Severity Error -Code 'choice-invalid' -Field $Field -Value $item `
                        -Message "A value for the choice field '$name' is not one of its choices ($($choices -join ', '))."))
            continue
        }
        if ($multi -and -not $seen.Add($text)) {
            $issues.Add((New-ImportConversionIssue -Severity Warning -Code 'duplicate-value-removed' -Field $Field -Value $item `
                        -Message "A repeated item was kept once for the multi-value field '$name'."))
            continue
        }
        $output.Add($text)
    }

    if ($invalid) { return New-ImportConversionResult -Value $null -Issues $issues }
    $result = if ($multi) { , $output.ToArray() } else { $output[0] }
    New-ImportConversionResult -Value $result -Issues $issues
}
