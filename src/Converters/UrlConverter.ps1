# URL (hyperlink) converter (value-conversion D8).
#
# Input 'address' or 'address, description', split at the first ", ".
# Output 'address, description', the format PnP's -Values accepts.

$script:UrlSchemes = @('http', 'https', 'mailto')
$script:UrlMaximumLength = 255

function ConvertTo-UrlFieldValue {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Settings',
        Justification = 'Part of the converter contract (value-conversion D1).')]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $address = $null
    $description = $null
    if ($Value -is [string]) {
        $text = $Value.Trim()
        $split = $text.IndexOf(', ', [System.StringComparison]::Ordinal)
        if ($split -ge 0) {
            $address = $text.Substring(0, $split).Trim()
            $description = $text.Substring($split + 2).Trim()
        } else {
            $address = $text
        }
    }

    $uri = $null
    $valid = $address -and $address.Length -le $script:UrlMaximumLength -and
    [System.Uri]::TryCreate($address, [System.UriKind]::Absolute, [ref] $uri) -and
    $uri.Scheme -in $script:UrlSchemes
    if (-not $valid) {
        return New-ImportConversionResult -Value $null -Issues @(
            New-ImportConversionIssue -Severity Error -Code 'url-invalid' -Field $Field -Value $Value `
                -Message ("The value for the hyperlink field '$($Field.InternalName)' is not an absolute http, https or mailto " +
                "address of at most $script:UrlMaximumLength characters."))
    }
    if (-not $description) { $description = $address }
    New-ImportConversionResult -Value "$address, $description"
}
