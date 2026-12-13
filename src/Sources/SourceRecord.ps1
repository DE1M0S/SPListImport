# The neutral record model (source-adapters, design D1/D2/D4/D5/D6).
#
# Record
#   Locator : { Source; Display; Parts }   Source = file name only, never the path
#   Fields  : ordered dictionary name -> neutral value
#   Issues  : list of { Severity; Code; Field; Message; Value }. Message never
#             contains a source value. Value (optional) is the offending value,
#             kept apart so that reports include it only on opt-in
#             (import-reporting D5).
#   Values  : $null until the conversion stage sets it: ordered dictionary
#             target internal name -> SharePoint-ready value (null values left out)
#   Status  : $null until set (Empty here; Invalid/Valid/Unchanged by
#             validation; Created/Updated/Failed/Unknown by the write stage)
#   ItemId  : the matched item (update/upsert, set by validation) or the
#             created item (set by the write stage); $null otherwise
#   Action  : $null until validation plans the write: Create or Update
#             (item-update); Current: the matched item's field values;
#             Changes: list of { Field; Old; New } for an Update
#
# Neutral values: $null, [string], [decimal], [bool], [datetime] (or
# [datetimeoffset] when the source states an offset), or [object[]] of
# non-null scalars of those kinds.

function New-SourceRecord {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        # File name of the source (not the full path).
        [Parameter(Mandatory)]
        [string] $Source,

        # Human-readable position, e.g. "projects.xlsx, worksheet Import, row 17".
        [Parameter(Mandatory)]
        [string] $Display,

        # Adapter-specific structured position, e.g. @{ worksheet = 'Import'; row = 17 }.
        [System.Collections.IDictionary] $Parts = @{},

        [System.Collections.Specialized.OrderedDictionary] $Fields = [ordered]@{}
    )

    $partsCopy = [ordered]@{}
    foreach ($key in $Parts.Keys) { $partsCopy[$key] = $Parts[$key] }

    [pscustomobject]@{
        PSTypeName = 'SPListImport.SourceRecord'
        Locator    = [pscustomobject]@{ Source = $Source; Display = $Display; Parts = $partsCopy }
        Fields     = $Fields
        Issues     = [System.Collections.Generic.List[object]]::new()
        Values     = $null
        Status     = $null
        ItemId     = $null
        Action     = $null
        Current    = $null
        Changes    = $null
    }
}

function Add-SourceRecordIssue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Record,

        # Stable kebab-case code, e.g. 'read-number-out-of-range'.
        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
        [string] $Code,

        # Message without the offending value (import-reporting D5).
        [Parameter(Mandatory)]
        [string] $Message,

        [AllowNull()]
        [string] $Field,

        [ValidateSet('Error', 'Warning')]
        [string] $Severity = 'Error',

        # The offending value; never part of Message (import-reporting D5).
        [AllowNull()]
        [object] $Value
    )

    $Record.Issues.Add([pscustomobject]@{
            Severity = $Severity
            Code     = $Code
            Field    = $Field
            Message  = $Message
            Value    = $Value
        })
}

function ConvertTo-SourceValue {
    <#
    .SYNOPSIS
        Normalizes a value from a source library to a neutral value.
    .OUTPUTS
        An object with Value (the neutral value) and, when the value cannot be
        represented, Code and Message for a read issue (Value is then $null).
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object] $InputObject,

        # Internal: list items must be scalars.
        [switch] $ScalarOnly
    )

    $value = $InputObject
    if ($value -is [System.Management.Automation.PSObject]) { $value = $value.PSObject.BaseObject }

    $ok = { param($v) [pscustomobject]@{ Value = $v; Code = $null; Message = $null } }
    $fail = { param($code, $message) [pscustomobject]@{ Value = $null; Code = $code; Message = $message } }

    if ($null -eq $value -or $value -is [System.DBNull]) { return & $ok $null }

    if ($value -is [string] -or $value -is [char]) {
        $text = [string] $value
        if ([string]::IsNullOrWhiteSpace($text)) { return & $ok $null }
        return & $ok $text
    }

    if ($value -is [bool]) { return & $ok $value }
    if ($value -is [datetime] -or $value -is [datetimeoffset]) { return & $ok $value }

    if ($value -is [double] -or $value -is [single]) {
        $double = [double] $value
        if ([double]::IsNaN($double) -or [double]::IsInfinity($double)) {
            return & $fail 'read-number-not-finite' 'The number is not a finite value.'
        }
        try {
            # Convert.ToDecimal(double) rounds to 15 significant digits, which
            # removes binary noise (design D1).
            return & $ok ([System.Convert]::ToDecimal($double))
        } catch [System.OverflowException] {
            return & $fail 'read-number-out-of-range' 'The number is outside the supported range (about +/-7.9e28).'
        }
    }

    if ($value -is [decimal] -or $value -is [byte] -or $value -is [sbyte] -or $value -is [int16] -or
        $value -is [uint16] -or $value -is [int] -or $value -is [uint32] -or $value -is [long] -or
        $value -is [uint64] -or $value -is [System.Numerics.BigInteger]) {
        try {
            return & $ok ([decimal] $value)
        } catch {
            return & $fail 'read-number-out-of-range' 'The number is outside the supported range (about +/-7.9e28).'
        }
    }

    if (-not $ScalarOnly -and $value -is [System.Collections.IList] -and $value -isnot [System.Collections.IDictionary]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $value) {
            $converted = ConvertTo-SourceValue -InputObject $item -ScalarOnly
            if ($converted.Code) {
                return & $fail 'read-list-item-unsupported' "A list item cannot be read: $($converted.Message)"
            }
            if ($null -ne $converted.Value) { $items.Add($converted.Value) }
        }
        if ($items.Count -eq 0) { return & $ok $null }
        return & $ok $items.ToArray()
    }

    & $fail 'read-value-unsupported' "Values of type '$($value.GetType().Name)' are not supported."
}

function Set-SourceRecordField {
    <#
    .SYNOPSIS
        Normalizes a raw value and stores it in the record; adds a read issue
        (and stores $null) when the value cannot be represented.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes an in-memory record only.')]
    param(
        [Parameter(Mandatory)]
        [object] $Record,

        [Parameter(Mandatory)]
        [string] $Name,

        [AllowNull()]
        [object] $RawValue
    )

    $converted = ConvertTo-SourceValue -InputObject $RawValue
    if ($converted.Code) {
        Add-SourceRecordIssue -Record $Record -Field $Name -Code $converted.Code -Message $converted.Message
    }
    $Record.Fields[$Name] = $converted.Value
}

function Assert-UniqueSourceFieldName {
    <#
    .SYNOPSIS
        Trims field names and fails if two are equal, compared case-insensitively.
        Returns the trimmed names in order.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Name,

        # File name for the error message.
        [string] $Source
    )

    $trimmed = @($Name | ForEach-Object { if ($null -eq $_) { '' } else { $_.Trim() } })
    $groups = for ($i = 0; $i -lt $trimmed.Count; $i++) {
        [pscustomobject]@{ Name = $trimmed[$i]; Position = $i + 1 }
    }
    $duplicates = $groups | Where-Object Name | Group-Object { $_.Name.ToUpperInvariant() } | Where-Object Count -GT 1

    if ($duplicates) {
        $described = foreach ($group in $duplicates) {
            ($group.Group | ForEach-Object { "'$($_.Name)' (position $($_.Position))" }) -join ' and '
        }
        $where = if ($Source) { " in '$Source'" } else { '' }
        throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
                -Message "Duplicate field names$where (compared case-insensitively): $($described -join '; ').")
    }

    $trimmed
}

function Test-SourcePathDelivered {
    <#
    .SYNOPSIS
        Field paths in hierarchical sources (change add-nested-field-paths,
        design D5): $true when the skipped path is itself a field of the source
        or a field lies below it ('history' covers 'history' and 'history.at',
        not 'historyNote'). A record that skips content there would otherwise
        lose a value silently.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $FieldName
    )

    $prefix = "$Path."
    foreach ($name in $FieldName) {
        if ($name -ceq $Path -or $name.StartsWith($prefix, [System.StringComparison]::Ordinal)) { return $true }
    }
    $false
}

function Get-SourcePathText {
    # Describes how a field name was formed from its shape (design D4): the
    # length of each name on the path, e.g. 'owner.mail' with shape '5,4' is
    # "the path 'owner' > 'mail'"; with shape '10' "the name 'owner.mail'".
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Name, [Parameter(Mandatory)] [string] $Shape)
    $lengths = @($Shape.Split(',') | ForEach-Object { [int] $_ })
    if ($lengths.Count -eq 1) { return "the name '$Name'" }
    $segments = [System.Collections.Generic.List[string]]::new()
    $start = 0
    foreach ($length in $lengths) {
        $segments.Add("'$($Name.Substring($start, $length))'")
        $start += $length + 1
    }
    "the path $($segments -join ' > ')"
}

function Register-SourceFieldPath {
    <#
    .SYNOPSIS
        Records a field name with its shape (design D4) and returns $true the
        first time the name is seen. Throws DuplicateFieldName when the same
        name was formed differently before, e.g. a literal name 'owner.mail'
        and the path owner > mail.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Name -> shape, compared ordinally.
        [Parameter(Mandatory)]
        [System.Collections.Generic.Dictionary[string, string]] $Index,

        [Parameter(Mandatory)]
        [string] $Name,

        # The length of each name on the path, comma-separated.
        [Parameter(Mandatory)]
        [string] $Shape,

        [string] $Source
    )

    $existing = $null
    if (-not $Index.TryGetValue($Name, [ref] $existing)) {
        $Index[$Name] = $Shape
        return $true
    }
    if ($existing -ceq $Shape) { return $false }
    $where = if ($Source) { " in '$Source'" } else { '' }
    throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
            -Message ("Duplicate field names$where`: the field '$Name' comes from $(Get-SourcePathText -Name $Name -Shape $existing) " +
            "and from $(Get-SourcePathText -Name $Name -Shape $Shape). Rename one of them in the source."))
}

function Test-SourceRecordEmpty {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [object] $Record
    )

    if ($Record.Issues.Count -gt 0) { return $false }
    foreach ($value in $Record.Fields.Values) {
        if ($null -ne $value) { return $false }
    }
    $true
}

function Get-SourceReadStatistic {
    <#
    .SYNOPSIS
        Read statistics: records read, empty records skipped, records with read
        issues, and the remaining candidate records.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Record
    )

    $read = $Record.Count
    $empty = @($Record | Where-Object { Test-SourceRecordEmpty -Record $_ }).Count
    $withIssues = @($Record | Where-Object { $_.Issues.Count -gt 0 }).Count

    [pscustomobject]@{
        PSTypeName = 'SPListImport.SourceReadStatistic'
        Read       = $read
        Empty      = $empty
        WithIssues = $withIssues
        Candidates = $read - $empty - $withIssues
    }
}
