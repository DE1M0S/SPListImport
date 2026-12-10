# Text and Note converter (value-conversion "Text and Note values", "Rich text is encoded").

function ConvertTo-TextFieldValue {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Settings',
        Justification = 'Part of the converter contract (value-conversion D1).')]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $text = ConvertTo-ImportInvariantText $Value

    if ($Field.Type -eq 'Text') {
        if ($text.IndexOfAny([char[]] "`r`n") -ge 0) {
            return New-ImportConversionResult -Value $null -Issues @(
                New-ImportConversionIssue -Severity Error -Code 'text-line-break' -Field $Field -Value $Value `
                    -Message "The single-line text field '$($Field.InternalName)' cannot hold a line break.")
        }
        return New-ImportConversionResult -Value $text
    }

    $richText = $Field.PSObject.Properties['RichText']
    if ($richText -and $richText.Value) {
        # Shown literally, never interpreted as markup.
        $encoded = [System.Net.WebUtility]::HtmlEncode($text)
        $text = [regex]::Replace($encoded, '\r\n|\r|\n', '<br>')
    }
    New-ImportConversionResult -Value $text
}
