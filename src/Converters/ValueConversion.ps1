# Value conversion: the contract helpers, the conversion settings and the
# shared rules every converter relies on (value-conversion D1, D2).

function New-ImportConversionIssue {
    # Issue shape (design D1). Value is the offending value, kept apart from
    # Message so that reporting can leave it out (import-reporting D5).
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [Parameter(Mandatory)] [ValidateSet('Error', 'Warning')] [string] $Severity,
        [Parameter(Mandatory)] [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')] [string] $Code,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] [string] $Message,
        [AllowNull()] $Value
    )
    [pscustomobject]@{
        Severity = $Severity
        Code     = $Code
        Field    = $Field.InternalName
        Message  = $Message
        Value    = $Value
    }
}

function New-ImportConversionResult {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [AllowNull()] $Value,
        [object[]] $Issues = @(),
        # Resolver cache keys of the items matched by display name (user-display-name-resolution D5).
        [string[]] $DisplayNameMatches = @()
    )
    [pscustomobject]@{
        Value              = $Value
        Issues             = @($Issues | Where-Object { $null -ne $_ })
        DisplayNameMatches = @($DisplayNameMatches | Where-Object { $_ })
    }
}

function Get-ImportCulture {
    # The CultureInfo for the culture option ('invariant' or a culture name).
    [CmdletBinding()]
    [OutputType([System.Globalization.CultureInfo])]
    param([AllowNull()] [string] $Name)
    if (-not $Name -or $Name -eq 'invariant') { return [System.Globalization.CultureInfo]::InvariantCulture }
    [System.Globalization.CultureInfo]::GetCultureInfo($Name, $true)
}

function New-ImportConversionSetting {
    # The settings converters read: culture, date formats, multi-value
    # delimiter, the site's time zone (schema discovery), and for resolvers
    # the connection, lookupKeyFields and the run's resolver cache.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [AllowNull()] [string] $Culture = 'invariant',
        [AllowNull()] [string[]] $DateFormats = @(),
        [AllowNull()] [string] $MultiValueDelimiter = ';',
        [AllowNull()] [System.TimeZoneInfo] $TimeZone,
        [AllowNull()] $Connection,
        [AllowNull()] [System.Collections.IDictionary] $LookupKeyFields,
        [bool] $ResolveUserDisplayNames = $false,
        [bool] $SharePointExportValues = $false
    )
    [pscustomobject]@{
        Culture             = Get-ImportCulture -Name $Culture
        DateFormats         = @($DateFormats | Where-Object { $_ })
        MultiValueDelimiter = if ($MultiValueDelimiter) { $MultiValueDelimiter } else { ';' }
        TimeZone            = $TimeZone
        Connection          = $Connection
        LookupKeyFields     = if ($LookupKeyFields) { $LookupKeyFields } else { @{} }
        ResolveUserDisplayNames = $ResolveUserDisplayNames
        SharePointExportValues = $SharePointExportValues
        Cache               = New-ImportResolverCache
    }
}

function Test-ImportMultiValueField {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] $Field)
    $allowMultiple = $Field.PSObject.Properties['AllowMultipleValues']
    [bool] ($Field.Type -match '^MultiChoice$|Multi$' -or ($allowMultiple -and $allowMultiple.Value))
}

function ConvertTo-ImportInvariantText {
    # Culture-independent text of a neutral scalar: decimals without grouping
    # and trailing zeros, booleans as true/false, date-times in ISO 8601
    # (date only when a [datetime] is at midnight).
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value)
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    switch ($Value) {
        { $_ -is [string] } { return $_ }
        { $_ -is [bool] } { return $(if ($_) { 'true' } else { 'false' }) }
        { $_ -is [datetimeoffset] } { return $_.ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFFzzz", $invariant) }
        { $_ -is [datetime] } {
            if ($_.TimeOfDay -eq [timespan]::Zero) { return $_.ToString('yyyy-MM-dd', $invariant) }
            return $_.ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFF", $invariant)
        }
        { $_ -is [decimal] -or $_ -is [double] -or $_ -is [int] -or $_ -is [long] } {
            $text = ([decimal] $_).ToString($invariant)
            if ($text.Contains('.')) { $text = $text.TrimEnd('0').TrimEnd('.') }
            return $text
        }
    }
    [string] $Value
}

function Test-ImportSharePointExportValue {
    # Whether the option sharePointExportValues is on (settings built
    # elsewhere may not have the property).
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] $Settings)
    [bool] (Get-ObjectPropertyValue $Settings 'SharePointExportValues')
}

function ConvertFrom-ImportExportNotation {
    # The value as a SharePoint list export means it (sharepoint-export-values
    # design D2): with the option on, a Lookup or LookupMulti string of
    # 'Label;#ID' pairs becomes the list of its labels; the IDs of the source
    # list are ignored. Any other value is returned unchanged. Called by both
    # conversion paths, so that the resolver cache sees the same labels.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    if ($Value -isnot [string] -or $Field.Type -notin 'Lookup', 'LookupMulti' -or
        -not (Test-ImportSharePointExportValue -Settings $Settings) -or -not $Value.Contains(';#')) {
        return , $Value
    }
    $parts = @($Value.Split(';#') | ForEach-Object { $_.Trim() } | Where-Object { $_.Length -gt 0 })
    if ($parts.Count -lt 2 -or $parts.Count % 2 -ne 0) { return , $Value }
    $labels = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $parts.Count; $i += 2) {
        if ($parts[$i + 1] -notmatch '^\d+$') { return , $Value }
        $labels.Add($parts[$i])
    }
    , [object[]] $labels.ToArray()
}

function Get-ImportValueItem {
    # Items of a multi-value input (design D1, spec "Multi-value input"): a
    # list as it is, a string split at the delimiter, any other scalar as a
    # one-item list. With the option sharePointExportValues on, a string that
    # contains ';#' is split there instead (sharepoint-export-values D3).
    # Items are trimmed, empty items dropped, and repeated items kept once
    # (case-insensitive for text) with a warning.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    $raw = if ($Value -is [System.Collections.IList]) { @($Value) }
    elseif ($Value -is [string]) {
        $delimiter = $Settings.MultiValueDelimiter
        if ($Value.Contains(';#') -and (Test-ImportSharePointExportValue -Settings $Settings)) { $delimiter = ';#' }
        $Value.Split($delimiter)
    }
    else { @($Value) }

    $items = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $issues = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $raw) {
        if ($item -is [string]) { $item = $item.Trim() }
        if ($null -eq $item -or ($item -is [string] -and $item.Length -eq 0)) { continue }
        $key = ConvertTo-ImportInvariantText $item
        if (-not $seen.Add($key)) {
            $issues.Add((New-ImportConversionIssue -Severity Warning -Code 'duplicate-value-removed' -Field $Field -Value $item `
                        -Message "A repeated item was kept once for the multi-value field '$($Field.InternalName)'."))
            continue
        }
        $items.Add($item)
    }
    [pscustomobject]@{ Items = $items.ToArray(); Issues = $issues.ToArray() }
}

function ConvertTo-ImportFieldValue {
    <#
    .SYNOPSIS
        Converts one neutral value for one target field (value-conversion).
    .DESCRIPTION
        Applies the shared rules, then calls the converter registered for the
        field's type:
        - null (or an empty list) gives no value and no issue (D2);
        - a type without converter gives unsupported-field-type;
        - single-value fields take a one-item list as its item and reject
          longer lists (multiple-values-not-allowed);
        - multi-value fields get their items from Get-ImportValueItem, and the
          converter receives an array of non-null items.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    if ($Value -is [System.Management.Automation.PSObject]) { $Value = $Value.PSObject.BaseObject }
    $Value = ConvertFrom-ImportExportNotation -Value $Value -Field $Field -Settings $Settings
    if ($null -eq $Value -or ($Value -is [System.Collections.IList] -and $Value.Count -eq 0)) {
        return New-ImportConversionResult -Value $null
    }

    $entry = Get-ImportValueConverter -Type $Field.Type
    if (-not $entry) {
        return New-ImportConversionResult -Value $null -Issues @(
            New-ImportConversionIssue -Severity Error -Code 'unsupported-field-type' -Field $Field -Value $Value `
                -Message "The field '$($Field.InternalName)' has the type $($Field.Type), which is not supported; its value cannot be imported.")
    }

    $sharedIssues = @()
    if (Test-ImportMultiValueField -Field $Field) {
        $split = Get-ImportValueItem -Value $Value -Field $Field -Settings $Settings
        $sharedIssues = $split.Issues
        if ($split.Items.Count -eq 0) { return New-ImportConversionResult -Value $null -Issues $sharedIssues }
        $converterInput = $split.Items
    } elseif ($Value -is [System.Collections.IList]) {
        if ($Value.Count -gt 1) {
            return New-ImportConversionResult -Value $null -Issues @(
                New-ImportConversionIssue -Severity Error -Code 'multiple-values-not-allowed' -Field $Field -Value $Value `
                    -Message "The field '$($Field.InternalName)' holds one value, but the source has $($Value.Count).")
        }
        $converterInput = $Value[0]
    } else {
        $converterInput = $Value
    }

    $result = & $entry.Converter -Value $converterInput -Field $Field -Settings $Settings
    New-ImportConversionResult -Value $result.Value -Issues (@($sharedIssues) + @($result.Issues)) `
        -DisplayNameMatches @(Get-ObjectPropertyValue $result 'DisplayNameMatches')
}
