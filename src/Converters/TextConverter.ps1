# Text and Note converter (value-conversion "Text and Note values", "Rich text is encoded",
# "Edge whitespace in single-line text").

function ConvertTo-TextFieldValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $text = ConvertTo-ImportInvariantText $Value

    if ($Field.Type -eq 'Text') {
        $issues = @()
        if ($Value -is [string] -and (Test-ImportSharePointExportValue -Settings $Settings)) {
            # A SharePoint export may end a value with a line break
            # (sharepoint-export-values D4); the message holds no value.
            $trimmed = $text.Trim()
            if ($trimmed -ne $text) {
                $text = $trimmed
                $issues = @(New-ImportConversionIssue -Severity Warning -Code 'text-trimmed' -Field $Field -Value $Value `
                        -Message "Line breaks or spaces at the start or end of the value for the field '$($Field.InternalName)' were removed.")
            }
        }
        if ($text.IndexOfAny([char[]] "`r`n") -ge 0) {
            return New-ImportConversionResult -Value $null -Issues @(
                New-ImportConversionIssue -Severity Error -Code 'text-line-break' -Field $Field -Value $Value `
                    -Message "The single-line text field '$($Field.InternalName)' cannot hold a line break.")
        }
        return New-ImportConversionResult -Value $text -Issues $issues
    }

    $richText = $Field.PSObject.Properties['RichText']
    if ($richText -and $richText.Value) {
        # Shown literally, never interpreted as markup.
        $encoded = [System.Net.WebUtility]::HtmlEncode($text)
        $text = [regex]::Replace($encoded, '\r\n|\r|\n', '<br>')
    }
    New-ImportConversionResult -Value $text
}
