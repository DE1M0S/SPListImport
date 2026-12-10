# DateTime converter (value-conversion D5, D6).
#
# Output: UTC in ISO 8601 ('yyyy-MM-ddTHH:mm:ssZ'). A value without an offset
# is wall-clock time in the site's time zone; a value with an offset is that
# exact instant. Date-only fields take the calendar date as written and write
# midnight site-local.

$script:IsoDatePatterns = @(
    'yyyy-MM-dd',
    "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF",
    'yyyy-MM-dd HH:mm', 'yyyy-MM-dd HH:mm:ss', 'yyyy-MM-dd HH:mm:ss.FFFFFFF'
)
$script:OffsetSuffix = '(?:Z|[+-]\d{2}:?\d{2})$'
$script:MinimumDate = [datetime]::new(1900, 1, 1)
$script:MaximumDate = [datetime]::new(8900, 12, 31, 23, 59, 59)

function ConvertFrom-ImportDateText {
    <#
    .SYNOPSIS
        Parses a date string. Returns a [datetime] (Kind Unspecified, wall
        clock) or a [datetimeoffset] (the text states an offset), or $null.
    .DESCRIPTION
        Order (D5): each dateFormats pattern, then ISO 8601, then, only when
        no dateFormats are set, the culture's short date and short date-time
        patterns. A pattern with an offset specifier (z, K) is used only when
        the text really ends with an offset, so a missing offset never falls
        back to the machine's time zone.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Text,
        [Parameter(Mandatory)] $Settings
    )
    $text = $Text.Trim()
    $hasOffset = $text -match $script:OffsetSuffix
    $styles = [System.Globalization.DateTimeStyles]::None

    $try = {
        param([string[]] $Patterns, [System.Globalization.CultureInfo] $Culture)
        foreach ($pattern in $Patterns) {
            $wantsOffset = ($pattern -replace "'[^']*'", '') -cmatch '[zK]'
            if ($wantsOffset -ne $hasOffset) { continue }
            if ($wantsOffset) {
                $parsed = [datetimeoffset]::MinValue
                if ([datetimeoffset]::TryParseExact($text, $pattern, $Culture, $styles, [ref] $parsed)) { return $parsed }
            } else {
                $parsed = [datetime]::MinValue
                if ([datetime]::TryParseExact($text, $pattern, $Culture, $styles, [ref] $parsed)) {
                    return [datetime]::SpecifyKind($parsed, [System.DateTimeKind]::Unspecified)
                }
            }
        }
    }

    $result = & $try $Settings.DateFormats $Settings.Culture
    if ($null -ne $result) { return $result }

    $iso = $script:IsoDatePatterns + @($script:IsoDatePatterns | Where-Object { $_ -ne 'yyyy-MM-dd' } | ForEach-Object { $_ + 'K' })
    $result = & $try $iso ([System.Globalization.CultureInfo]::InvariantCulture)
    if ($null -ne $result) { return $result }

    if ($Settings.DateFormats.Count -eq 0) {
        $format = $Settings.Culture.DateTimeFormat
        $result = & $try @($format.ShortDatePattern, "$($format.ShortDatePattern) $($format.ShortTimePattern)") $Settings.Culture
    }
    $result
}

function ConvertTo-DateTimeFieldValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )

    $name = $Field.InternalName
    $fail = {
        param([string] $Code, [string] $Message)
        New-ImportConversionResult -Value $null -Issues @(
            New-ImportConversionIssue -Severity Error -Code $Code -Field $Field -Value $Value -Message $Message)
    }

    $parsed = $null
    if ($Value -is [datetimeoffset]) { $parsed = $Value }
    elseif ($Value -is [datetime]) {
        $parsed = if ($Value.Kind -eq [System.DateTimeKind]::Utc) { [datetimeoffset]::new($Value) } else { $Value }
    } elseif ($Value -is [string]) {
        $parsed = ConvertFrom-ImportDateText -Text $Value -Settings $Settings
    }
    if ($null -eq $parsed) {
        $formats = if ($Settings.DateFormats.Count -gt 0) { "the date formats $($Settings.DateFormats -join ', ') or " } else { '' }
        return & $fail 'date-invalid' ("The value for the date field '$name' is not a date in $($formats)ISO 8601 notation" +
            $(if ($Value -is [string]) { '.' } else { '; numbers are not read as dates.' }))
    }

    # The calendar date and time as written (offset ignored).
    $wallClock = if ($parsed -is [datetimeoffset]) { $parsed.DateTime } else { $parsed }
    if ($wallClock -lt $script:MinimumDate -or $wallClock -gt $script:MaximumDate) {
        return & $fail 'date-out-of-range' "The date for the field '$name' is outside the range SharePoint accepts (1900-01-01 to 8900-12-31)."
    }

    $dateOnly = $Field.PSObject.Properties['DateOnly']
    if ($dateOnly -and $dateOnly.Value) {
        if ($wallClock.TimeOfDay -ne [timespan]::Zero) {
            return & $fail 'date-has-time' "The date-only field '$name' accepts no time of day other than 00:00."
        }
        $parsed = [datetime]::SpecifyKind($wallClock.Date, [System.DateTimeKind]::Unspecified)
    }

    $issues = @()
    if ($parsed -is [datetimeoffset]) {
        $utc = $parsed.UtcDateTime
    } else {
        $zone = $Settings.TimeZone
        if (-not $zone) { throw [System.ArgumentException]::new('The conversion settings have no site time zone.') }
        if ($zone.IsInvalidTime($parsed)) {
            return & $fail 'date-invalid-local-time' "The local time for the field '$name' does not exist in the site's time zone (daylight saving time change)."
        }
        if ($zone.IsAmbiguousTime($parsed)) {
            # The earlier instant is the one with the larger UTC offset.
            $offset = ($zone.GetAmbiguousTimeOffsets($parsed) | Measure-Object -Property Ticks -Maximum).Maximum
            $utc = [datetime]::SpecifyKind($parsed - [timespan]::FromTicks($offset), [System.DateTimeKind]::Utc)
            $issues = @(New-ImportConversionIssue -Severity Warning -Code 'date-ambiguous-local-time' -Field $Field -Value $Value `
                    -Message "The local time for the field '$name' occurs twice in the site's time zone; the earlier one was used.")
        } else {
            $utc = [System.TimeZoneInfo]::ConvertTimeToUtc($parsed, $zone)
        }
    }
    New-ImportConversionResult -Value $utc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [System.Globalization.CultureInfo]::InvariantCulture) -Issues $issues
}
