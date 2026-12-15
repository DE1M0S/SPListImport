# List export: value formatters by SharePoint TypeAsString (design D6), the
# inverse of the converter registry. Each formatter turns the raw
# FieldValues value of an item into the form the importer reads back to the
# same value with default options: a string, a decimal, a long, a boolean,
# a list (object[]) for a multi-value field, or $null for no value.
#
# Formatter contract: param($Value, $Field, $Settings, $ItemId); returns
# the value. Warnings go to Add-ExportWarning; they name the field and the
# item ID, never a value.

$script:ExportValueFormatters = @{}

function Register-ExportValueFormatter {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Type,
        [Parameter(Mandatory)] [scriptblock] $Formatter
    )
    $script:ExportValueFormatters[$Type] = $Formatter
}

function Test-ExportValueFormatter {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [string] $Type)
    $script:ExportValueFormatters.ContainsKey($Type)
}

function New-ExportFormatSetting {
    # Per-run state of the formatters: site time zone, connection, the
    # principal and term caches, and the warnings.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param([Parameter(Mandatory)] [hashtable] $Context)
    [pscustomobject]@{
        TimeZone   = $Context.Schema.TimeZone.TimeZoneInfo
        Connection = $Context.Connection
        Users      = $null   # site user ID -> principal, loaded on first need
        Groups     = $null   # site group ID -> title, loaded on first need
        TermPaths  = @{}     # term set key -> (term GUID -> path)
        Warnings   = [System.Collections.Generic.List[object]]::new()
        Once       = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    }
}

function Add-ExportWarning {
    # Adds a warning { Code; Field; ItemId; Message }. -Once: one warning
    # per code and field, without an item ID.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Settings,
        [Parameter(Mandatory)] [string] $Code,
        [Parameter(Mandatory)] $Field,
        [AllowNull()] $ItemId,
        [Parameter(Mandatory)] [string] $Message,
        [switch] $Once
    )
    if ($Once) {
        if (-not $Settings.Once.Add("$Code|$($Field.InternalName)")) { return }
        $ItemId = $null
    }
    $Settings.Warnings.Add([pscustomobject]@{
            Code    = $Code
            Field   = $Field.InternalName
            ItemId  = $ItemId
            Message = $Message
        })
}

function Test-ExportEmptyValue {
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] $Value)
    $null -eq $Value -or ($Value -is [string] -and $Value -eq '')
}

function Get-ExportValueList {
    # The items of a raw multi-value value (array, CSOM collection, or a
    # single value), without $null, one by one into the pipeline.
    [CmdletBinding()]
    param([AllowNull()] $Value)
    $items = if ($Value -is [string] -or $Value -is [System.Collections.IDictionary]) { @($Value) }
    elseif ($Value -is [System.Collections.IEnumerable]) { @(foreach ($v in $Value) { $v }) }
    else { @($Value) }
    foreach ($item in $items) { if ($null -ne $item) { $item } }
}

function Format-ExportValue {
    # The export form of one raw value, by the field's type; unknown types
    # as text with export-type-as-text (once per field).
    [CmdletBinding()]
    param([AllowNull()] $Value, [Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings, [AllowNull()] $ItemId)

    if (Test-ExportEmptyValue $Value) { return $null }
    $formatter = $script:ExportValueFormatters[[string] $Field.Type]
    if (-not $formatter) {
        Add-ExportWarning -Settings $Settings -Code 'export-type-as-text' -Field $Field -ItemId $ItemId -Once `
            -Message "The field '$($Field.InternalName)' has the type '$($Field.Type)', which the export has no value form for. Its values were written as text; the importer cannot write this type."
        $formatter = $script:ExportValueFormatters['Text']
    }
    $result = & $formatter $Value $Field $Settings $ItemId
    if ($result -is [array]) {
        if ($result.Count -eq 0) { return $null }
        return , $result
    }
    if (Test-ExportEmptyValue $result) { return $null }
    $result
}

function ConvertTo-ExportRow {
    # One row: { Id; Values } with Values an ordered header -> export value.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Item, [Parameter(Mandatory)] [object[]] $Column, [Parameter(Mandatory)] $Settings)
    $fieldValues = Get-ObjectPropertyValue $Item 'FieldValues'
    $id = Get-ObjectPropertyValue $Item 'Id'
    if ($null -eq $id) { $id = Get-ObjectPropertyValue $fieldValues 'ID' }
    $values = [ordered]@{}
    foreach ($entry in $Column) {
        $raw = Get-ObjectPropertyValue $fieldValues $entry.Field.InternalName
        $values[$entry.Header] = Format-ExportValue -Value $raw -Field $entry.Field -Settings $Settings -ItemId $id
    }
    [pscustomobject]@{ Id = $id; Values = $values }
}

function ConvertTo-ExportText {
    # Text form of a raw scalar: lookup-like objects by their shown value.
    param([AllowNull()] $Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [string]) { return $Value }
    foreach ($name in 'LookupValue', 'Label', 'Url') {
        $text = Get-ObjectPropertyValue $Value $name
        if ($null -ne $text) { return [string] $text }
    }
    ConvertTo-ImportInvariantText $Value
}

function ConvertTo-ExportPlainText {
    # Flattens rich text (D9): line breaks for <br> and block ends, other
    # tags removed, character references decoded, blank lines collapsed.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Html)
    $text = $Html -replace '\r\n?', "`n"
    $text = $text -replace '(?i)<br\s*/?>', "`n"
    $text = $text -replace '(?i)</(p|div|li|h[1-6]|tr|blockquote|pre)\s*>', "`n"
    $text = $text -replace '<[^>]*>', ''
    $text = [System.Net.WebUtility]::HtmlDecode($text)
    $text = $text.Replace([string] [char] 0x200B, '').Replace([char] 0x00A0, ' ')
    $text = $text -replace '[ \t]+\n', "`n"
    $text = $text -replace '\n{3,}', "`n`n"
    $text.Trim()
}

function Format-ExportDateTime {
    # D8: the UTC value in the site time zone. Date-only fields as
    # yyyy-MM-dd; date-times as yyyy-MM-ddTHH:mm:ss, with the offset when
    # that local time occurs twice (the fall daylight-saving change).
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Value, [Parameter(Mandatory)] $Field, [Parameter(Mandatory)] [TimeZoneInfo] $TimeZone)
    $invariant = [cultureinfo]::InvariantCulture
    $utc = if ($Value -is [datetimeoffset]) { $Value.UtcDateTime }
    elseif ($Value -is [datetime]) {
        switch ($Value.Kind) {
            'Local' { $Value.ToUniversalTime() }
            default { [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc) }
        }
    } else {
        $parsed = [datetimeoffset]::MinValue
        if (-not [datetimeoffset]::TryParse("$Value", $invariant, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref] $parsed)) {
            return [string] $Value
        }
        $parsed.UtcDateTime
    }
    $local = [TimeZoneInfo]::ConvertTimeFromUtc($utc, $TimeZone)
    if ($Field.DateOnly) { return $local.ToString('yyyy-MM-dd', $invariant) }
    $text = $local.ToString("yyyy-MM-dd'T'HH:mm:ss", $invariant)
    if ($TimeZone.IsAmbiguousTime($local)) {
        $text += [datetimeoffset]::new($local, $TimeZone.GetUtcOffset($utc)).ToString('zzz', $invariant)
    }
    $text
}

function Get-ExportSitePrincipal {
    # Site users (Get-PnPUser) and site groups (Get-PnPGroup) by ID, each
    # read once per run on first need.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Settings, [Parameter(Mandatory)] [ValidateSet('Users', 'Groups')] [string] $Kind)
    if ($null -eq $Settings.$Kind) {
        $connection = if ($Settings.Connection) { @{ Connection = $Settings.Connection } } else { @{} }
        $index = @{}
        $principals = if ($Kind -eq 'Users') { @(Get-PnPUser @connection) } else { @(Get-PnPGroup @connection) }
        foreach ($principal in $principals) {
            $id = Get-ImportLoadedValue $principal 'Id'
            if ($null -ne $id) { $index[[int] $id] = $principal }
        }
        $Settings.$Kind = $index
    }
    $Settings.$Kind
}

function Format-ExportPerson {
    # D7: e-mail; else the site user's e-mail or login name; else the site
    # group's title; else the display name with export-person-unresolved.
    param($Value, $Field, $Settings, $ItemId)
    $email = "$(Get-ObjectPropertyValue $Value 'Email')".Trim()
    if ($email) { return $email }
    $id = Get-ObjectPropertyValue $Value 'LookupId'
    if ($null -ne $id) {
        $user = (Get-ExportSitePrincipal -Settings $Settings -Kind Users)[[int] $id]
        if ($user) {
            $userEmail = "$(Get-ImportLoadedValue $user 'Email')".Trim()
            if ($userEmail) { return $userEmail }
            $login = "$(Get-ImportLoadedValue $user 'LoginName')".Trim()
            if ($login) { return $login }
        }
        $group = (Get-ExportSitePrincipal -Settings $Settings -Kind Groups)[[int] $id]
        if ($group) {
            $title = "$(Get-ImportLoadedValue $group 'Title')".Trim()
            if ($title) { return $title }
        }
    }
    Add-ExportWarning -Settings $Settings -Code 'export-person-unresolved' -Field $Field -ItemId $ItemId `
        -Message ("A person in the field '$($Field.InternalName)' has no e-mail address or login name in the site; its display name was written. " +
        'The importer reads display names only with -ResolveUserDisplayNames.')
    "$(Get-ObjectPropertyValue $Value 'LookupValue')"
}

function Get-ExportTermPath {
    # Term GUID -> full path of default labels for the field's term set,
    # read once per term set and run (D7).
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings)
    $key = "$($Field.TermStoreId)|$($Field.TermSetId)"
    if (-not $Settings.TermPaths.ContainsKey($key)) {
        $paths = @{}
        if ($Field.TermSetId) {
            foreach ($term in @(Get-ImportTermSetTerm -Field $Field -Settings $Settings)) {
                $labels = @($term.Chain | ForEach-Object { ConvertTo-ImportTermLabelKey $_.Name })
                $paths[$term.Id] = $labels -join " $($script:TermPathSeparator) "
            }
        }
        $Settings.TermPaths[$key] = $paths
    }
    $Settings.TermPaths[$key]
}

function Format-ExportTerm {
    param($Value, $Field, $Settings, $ItemId)
    $raw = "$(Get-ObjectPropertyValue $Value 'TermGuid')"
    $guid = [guid]::Empty
    if (-not [guid]::TryParse($raw, [ref] $guid)) { return ConvertTo-ExportText $Value }
    $path = (Get-ExportTermPath -Field $Field -Settings $Settings)[$guid.ToString()]
    if ($path) { return $path }
    Add-ExportWarning -Settings $Settings -Code 'export-term-not-found' -Field $Field -ItemId $ItemId `
        -Message "A term in the field '$($Field.InternalName)' is no longer in the field's term set; its GUID was written."
    $guid.ToString()
}

function Register-BuiltInExportValueFormatter {
    # The built-in formatters (D6 table).
    [CmdletBinding()]
    param()

    $text = { param($Value) ConvertTo-ExportText $Value }
    foreach ($type in 'Text', 'Choice') { Register-ExportValueFormatter -Type $type -Formatter $text }

    Register-ExportValueFormatter -Type 'Note' -Formatter {
        param($Value, $Field, $Settings, $ItemId)
        $plain = ConvertTo-ExportText $Value
        if (-not $Field.RichText) { return $plain }
        Add-ExportWarning -Settings $Settings -Code 'export-rich-text-flattened' -Field $Field -ItemId $ItemId -Once `
            -Message "The rich-text field '$($Field.InternalName)' was written as plain text; its formatting was lost."
        ConvertTo-ExportPlainText $plain
    }

    Register-ExportValueFormatter -Type 'MultiChoice' -Formatter {
        param($Value)
        $items = if ($Value -is [string]) { @($Value -split ';#' | Where-Object { $_ -ne '' }) } else { @(Get-ExportValueList $Value) }
        , @($items | ForEach-Object { ConvertTo-ExportText $_ })
    }

    $number = {
        param($Value)
        if ($Value -is [string]) {
            $parsed = [decimal] 0
            if ([decimal]::TryParse($Value, [System.Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref] $parsed)) { return $parsed }
            return $Value
        }
        [decimal] $Value
    }
    foreach ($type in 'Number', 'Currency') { Register-ExportValueFormatter -Type $type -Formatter $number }

    $integer = {
        param($Value)
        if ($Value -is [string]) {
            $parsed = [long] 0
            if ([long]::TryParse($Value, [System.Globalization.NumberStyles]::Integer, [cultureinfo]::InvariantCulture, [ref] $parsed)) { return $parsed }
            return $Value
        }
        [long] $Value
    }
    foreach ($type in 'Integer', 'Counter') { Register-ExportValueFormatter -Type $type -Formatter $integer }

    Register-ExportValueFormatter -Type 'Boolean' -Formatter {
        param($Value)
        if ($Value -is [bool]) { return $Value }
        $text = "$Value".Trim()
        if ($text -in '1', 'true', 'yes') { return $true }
        if ($text -in '0', 'false', 'no') { return $false }
        $text
    }

    Register-ExportValueFormatter -Type 'DateTime' -Formatter {
        param($Value, $Field, $Settings)
        Format-ExportDateTime -Value $Value -Field $Field -TimeZone $Settings.TimeZone
    }

    Register-ExportValueFormatter -Type 'URL' -Formatter {
        param($Value)
        if ($Value -is [string]) { return $Value }
        $url = "$(Get-ObjectPropertyValue $Value 'Url')".Trim()
        $description = "$(Get-ObjectPropertyValue $Value 'Description')".Trim()
        if (-not $url) { return $null }
        if (-not $description -or $description -eq $url) { return $url }
        "$url, $description"
    }

    $person = {
        param($Value, $Field, $Settings, $ItemId)
        $items = @(Get-ExportValueList $Value | ForEach-Object { Format-ExportPerson $_ $Field $Settings $ItemId })
        if ($Field.Type -eq 'UserMulti' -or $Field.AllowMultipleValues) { return , $items }
        $items | Select-Object -First 1
    }
    foreach ($type in 'User', 'UserMulti') { Register-ExportValueFormatter -Type $type -Formatter $person }

    $lookup = {
        param($Value, $Field)
        $items = @(Get-ExportValueList $Value | ForEach-Object { ConvertTo-ExportText $_ } | Where-Object { $_ -ne '' })
        if ($Field.Type -eq 'LookupMulti' -or $Field.AllowMultipleValues) { return , $items }
        $items | Select-Object -First 1
    }
    foreach ($type in 'Lookup', 'LookupMulti') { Register-ExportValueFormatter -Type $type -Formatter $lookup }

    $term = {
        param($Value, $Field, $Settings, $ItemId)
        $items = @(Get-ExportValueList $Value | ForEach-Object { Format-ExportTerm $_ $Field $Settings $ItemId })
        if ($Field.Type -eq 'TaxonomyFieldTypeMulti' -or $Field.AllowMultipleValues) { return , $items }
        $items | Select-Object -First 1
    }
    foreach ($type in 'TaxonomyFieldType', 'TaxonomyFieldTypeMulti') { Register-ExportValueFormatter -Type $type -Formatter $term }
}

Register-BuiltInExportValueFormatter
