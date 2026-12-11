# JSON source adapter (json-source; change add-json-source-adapter, V2).
#
# Reads the file with System.Text.Json.JsonDocument, not ConvertFrom-Json
# (design D1): no date inference, duplicate keys stay visible, and numbers
# keep their exact digits. The document is held in memory and disposed after
# each read.
#
# Flat-field policy (shared with XML in V3): the properties of each record
# object become fields; arrays of scalars become lists; objects and arrays
# that contain objects or arrays are nested content and are skipped and
# counted. The field set is the union over all records, in order of first
# occurrence.

$script:JsonNumberStyle = [System.Globalization.NumberStyles]::Float

function Open-JsonSourceDocument {
    <#
    .SYNOPSIS
        Parses the file strictly (no comments, no trailing commas) and returns
        the JsonDocument. The caller disposes it. Throws SourceEncodingInvalid
        for a file that is not UTF-8 and SourceUnreadable, with the position,
        for invalid JSON.
    #>
    [CmdletBinding()]
    [OutputType([System.Text.Json.JsonDocument])]
    param([Parameter(Mandatory)] [string] $Path)

    $source = Split-Path -Leaf $Path
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    try {
        # JSON is UTF-8 (RFC 8259). JsonDocument accepts invalid UTF-8 inside
        # strings and fails only when the value is read, so check it first.
        $null = [System.Text.UTF8Encoding]::new($false, $true).GetCharCount($bytes)
    } catch [System.Text.DecoderFallbackException] {
        throw (New-ImportError -Name 'SourceEncodingInvalid' -Category InvalidData -TargetObject $source `
                -InnerException $_.Exception -Message "'$source' is not valid UTF-8. JSON files must be UTF-8 encoded.")
    }

    $options = [System.Text.Json.JsonDocumentOptions]::new()
    $options.AllowTrailingCommas = $false
    $options.CommentHandling = [System.Text.Json.JsonCommentHandling]::Disallow
    $stream = [System.IO.MemoryStream]::new($bytes, $false)   # Parse(Stream) skips a UTF-8 byte-order mark
    try {
        [System.Text.Json.JsonDocument]::Parse($stream, $options)
    } catch {
        $exception = $_.Exception
        while ($exception -and $exception -isnot [System.Text.Json.JsonException]) { $exception = $exception.InnerException }
        if (-not $exception) { throw }
        $where = if ($null -ne $exception.LineNumber) { "line $($exception.LineNumber + 1), position $($exception.BytePositionInLine + 1)" } else { 'unknown position' }
        $reason = ($exception.Message -replace '\s*(Path: .*)?LineNumber: \d+ \| BytePositionInLine: \d+\.?\s*$', '').Trim()
        throw (New-ImportError -Name 'SourceUnreadable' -Category InvalidData -TargetObject $source -InnerException $exception `
                -Message "'$source' is not valid JSON ($where): $reason")
    } finally {
        $stream.Dispose()
    }
}

function Get-JsonRecordArray {
    <#
    .SYNOPSIS
        Selects the record array (design D3): the root array, or the array at
        the dot-separated property path. Returns @{ Array; Path } where Path is
        the JSON path prefix of the records, e.g. '$.export.projects'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Text.Json.JsonElement] $Root,
        [AllowNull()] [AllowEmptyString()] [string] $RecordPath,
        [Parameter(Mandatory)] [string] $Source
    )

    if (-not $RecordPath) {
        if ($Root.ValueKind -ne [System.Text.Json.JsonValueKind]::Array) {
            throw (New-ImportError -Name 'RecordPathRequired' -Category InvalidData -TargetObject $Source `
                    -Message ("The root value of '$Source' is $(Get-JsonKindText $Root.ValueKind), not an array of records. " +
                    'Give the path to the record array with -RecordPath (or source.recordPath in the profile), for example -RecordPath export.projects.'))
        }
        return [pscustomobject]@{ Array = $Root; Path = '$' }
    }

    $segments = $RecordPath.Split('.')
    if (@($segments | Where-Object { -not $_.Trim() }).Count -gt 0) {
        throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidArgument -TargetObject $RecordPath `
                -Message "The record path '$RecordPath' is not valid: use property names separated by dots, for example export.projects.")
    }
    $current = $Root
    $walked = '$'
    foreach ($segment in $segments) {
        if ($current.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) {
            throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidData -TargetObject $RecordPath `
                    -Message "The record path '$RecordPath' does not lead to an array in '$Source': '$walked' is $(Get-JsonKindText $current.ValueKind), not an object.")
        }
        $found = $false
        foreach ($property in $current.EnumerateObject()) {
            if ($property.Name -ceq $segment) { $current = $property.Value; $found = $true; break }
        }
        if (-not $found) {
            throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidData -TargetObject $RecordPath `
                    -Message "The record path '$RecordPath' does not lead to an array in '$Source': '$walked' has no property '$segment' (names are case-sensitive).")
        }
        $walked = "$walked.$segment"
    }
    if ($current.ValueKind -ne [System.Text.Json.JsonValueKind]::Array) {
        throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidData -TargetObject $RecordPath `
                -Message "The record path '$RecordPath' does not lead to an array in '$Source': '$walked' is $(Get-JsonKindText $current.ValueKind).")
    }
    [pscustomobject]@{ Array = $current; Path = $walked }
}

function Get-JsonKindText {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [System.Text.Json.JsonValueKind] $Kind)
    switch ($Kind) {
        'Object' { 'an object' }
        'Array' { 'an array' }
        'String' { 'a string' }
        'Number' { 'a number' }
        'Null' { 'null' }
        default { 'a boolean' }
    }
}

function ConvertFrom-JsonScalar {
    <#
    .SYNOPSIS
        Maps a scalar JSON value to a neutral value (design D1). Returns
        @{ Value; Code; Message }. Numbers are parsed from their raw text, so
        12.50 keeps its scale; strings are never converted.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element)

    switch ($Element.ValueKind) {
        'String' { return [pscustomobject]@{ Value = $Element.GetString(); Code = $null; Message = $null } }
        'True' { return [pscustomobject]@{ Value = $true; Code = $null; Message = $null } }
        'False' { return [pscustomobject]@{ Value = $false; Code = $null; Message = $null } }
        'Null' { return [pscustomobject]@{ Value = $null; Code = $null; Message = $null } }
        'Number' {
            try {
                $number = [decimal]::Parse($Element.GetRawText(), $script:JsonNumberStyle, [cultureinfo]::InvariantCulture)
                return [pscustomobject]@{ Value = $number; Code = $null; Message = $null }
            } catch {
                return [pscustomobject]@{ Value = $null; Code = 'read-number-out-of-range'; Message = 'The number is outside the supported range (about +/-7.9e28).' }
            }
        }
    }
    throw "Not a JSON scalar: $($Element.ValueKind)"
}

function Test-JsonNested {
    # $true for an object, or an array that contains an object or an array.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element)
    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) { return $true }
    if ($Element.ValueKind -ne [System.Text.Json.JsonValueKind]::Array) { return $false }
    foreach ($item in $Element.EnumerateArray()) {
        if ($item.ValueKind -in [System.Text.Json.JsonValueKind]::Object, [System.Text.Json.JsonValueKind]::Array) { return $true }
    }
    $false
}

function Get-JsonRecordProperty {
    <#
    .SYNOPSIS
        Walks one record object: returns @{ Values (ordered name -> JsonElement,
        flat properties only, first occurrence); Nested (names of nested
        properties); Duplicates (names seen more than once) }. Names are
        trimmed; duplicates compare case-sensitively (design D2).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element)

    $values = [ordered]@{}
    $nested = [System.Collections.Generic.List[string]]::new()
    $duplicates = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $emptyName = $false
    foreach ($property in $Element.EnumerateObject()) {
        $name = $property.Name.Trim()
        if (-not $name) { $emptyName = $true; continue }
        if (-not $seen.Add($name)) {
            if (-not $duplicates.Contains($name)) { $duplicates.Add($name) }
            continue
        }
        if (Test-JsonNested -Element $property.Value) { $nested.Add($name) } else { $values[$name] = $property.Value }
    }
    [pscustomobject]@{ Values = $values; Nested = $nested; Duplicates = $duplicates; EmptyName = $emptyName }
}

function Read-JsonDocumentRecord {
    <#
    .SYNOPSIS
        Shared JSON implementation. With -InfoOnly it returns the source info
        (field union and the nested properties with their record counts,
        design D5); otherwise it emits one record per element of the record array.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [System.Collections.IDictionary] $Options = @{},
        [switch] $InfoOnly
    )

    $source = Split-Path -Leaf $Path
    $document = Open-JsonSourceDocument -Path $Path
    try {
        $selected = Get-JsonRecordArray -Root $document.RootElement -RecordPath $Options['recordPath'] -Source $source

        # Pass 1 over the parsed document: the field union in order of first
        # occurrence, and per nested property the number of records it is in.
        $fieldNames = [System.Collections.Generic.List[string]]::new()
        $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $nestedCount = [ordered]@{}
        $walked = [System.Collections.Generic.List[object]]::new()
        foreach ($element in $selected.Array.EnumerateArray()) {
            if ($element.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { $walked.Add($null); continue }
            $properties = Get-JsonRecordProperty -Element $element
            $walked.Add($properties)
            foreach ($name in $properties.Values.Keys) {
                if ($known.Add($name)) { $fieldNames.Add($name) }
            }
            foreach ($name in $properties.Nested) { $nestedCount[$name] = 1 + [int] $nestedCount[$name] }
        }
        $names = @(Assert-UniqueSourceFieldName -Name ([string[]] $fieldNames.ToArray()) -Source $source)

        if ($InfoOnly) {
            $skipped = @(foreach ($name in $nestedCount.Keys) { [pscustomobject]@{ Name = $name; Records = [int] $nestedCount[$name] } })
            return [pscustomobject]@{
                FieldNames = [string[]] $names
                Details    = [ordered]@{ recordPath = $selected.Path; records = $walked.Count; skippedNested = $skipped }
            }
        }

        $index = 0
        foreach ($element in $selected.Array.EnumerateArray()) {
            $jsonPath = "$($selected.Path)[$index]"
            $record = New-SourceRecord -Source $source -Display "$source, $jsonPath" -Parts ([ordered]@{ path = $jsonPath; index = $index })
            $properties = $walked[$index]
            $index++
            foreach ($name in $names) { $record.Fields[$name] = $null }

            if ($null -eq $properties) {
                Add-SourceRecordIssue -Record $record -Code 'read-record-not-object' `
                    -Message "An object was expected for the record, but the element is $(Get-JsonKindText $element.ValueKind)."
                $record
                continue
            }
            foreach ($name in $properties.Duplicates) {
                Add-SourceRecordIssue -Record $record -Field $name -Code 'read-duplicate-property' `
                    -Message "The record contains the property '$name' more than once."
            }
            if ($properties.EmptyName) {
                Add-SourceRecordIssue -Record $record -Code 'read-property-name-empty' -Message 'The record contains a property with an empty name.'
            }
            foreach ($name in $properties.Nested) {
                # A property that is a field in other records but nested here
                # would silently lose this record's value.
                if ($known.Contains($name)) {
                    Add-SourceRecordIssue -Record $record -Field $name -Code 'read-value-nested' `
                        -Message "The property '$name' holds nested content (an object or an array of objects or arrays) in this record; only values and lists of values can be imported."
                }
            }
            foreach ($name in $properties.Values.Keys) {
                $value = $properties.Values[$name]
                if ($value.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
                    $items = [System.Collections.Generic.List[object]]::new()
                    $failed = $null
                    foreach ($item in $value.EnumerateArray()) {
                        $scalar = ConvertFrom-JsonScalar -Element $item
                        if ($scalar.Code) { $failed = $scalar; break }
                        if ($null -ne $scalar.Value) { $items.Add($scalar.Value) }
                    }
                    if ($failed) {
                        Add-SourceRecordIssue -Record $record -Field $name -Code $failed.Code -Message "A list item cannot be read: $($failed.Message)"
                        continue
                    }
                    Set-SourceRecordField -Record $record -Name $name -RawValue ([object[]] $items.ToArray())
                    continue
                }
                $scalar = ConvertFrom-JsonScalar -Element $value
                if ($scalar.Code) {
                    Add-SourceRecordIssue -Record $record -Field $name -Code $scalar.Code -Message $scalar.Message
                    continue
                }
                Set-SourceRecordField -Record $record -Name $name -RawValue $scalar.Value
            }
            $record
        }
    } finally {
        $document.Dispose()
    }
}

function Get-JsonSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-JsonDocumentRecord -Path $Path -Options $Options -InfoOnly
}

function Read-JsonSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-JsonDocumentRecord -Path $Path -Options $Options
}
