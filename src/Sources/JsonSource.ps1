# JSON source adapter (json-source; change add-json-source-adapter, V2).
#
# Reads the file with System.Text.Json.JsonDocument, not ConvertFrom-Json
# (design D1): no date inference, duplicate keys stay visible, and numbers
# keep their exact digits. The document is held in memory and disposed after
# each read.
#
# Field policy (shared with XML; change add-nested-field-paths): the
# properties of each record object become fields; objects are flattened into
# path fields at any depth ('owner.mail'); arrays of scalars become lists;
# arrays that contain objects or arrays are skipped and counted. The field set
# is the union over all records, in order of first occurrence.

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
    # $true for an array that contains an object or an array (not imported).
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element)
    foreach ($item in $Element.EnumerateArray()) {
        if ($item.ValueKind -in [System.Text.Json.JsonValueKind]::Object, [System.Text.Json.JsonValueKind]::Array) { return $true }
    }
    $false
}

function Add-JsonObjectEntry {
    # One level of the record walk (design D3): adds the values of an object to
    # $State, recursing into objects with the path as the prefix.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $State,
        [Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element,
        [AllowEmptyString()] [string] $Prefix,
        [AllowEmptyString()] [string] $Shape
    )

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($property in $Element.EnumerateObject()) {
        $name = $property.Name.Trim()
        if (-not $name) { $State.EmptyName = $true; continue }
        $path = if ($Prefix) { "$Prefix.$name" } else { $name }
        if (-not $seen.Add($name)) {
            if (-not $State.Duplicates.Contains($path)) { $State.Duplicates.Add($path) }
            continue
        }
        $shape = if ($Prefix) { "$Shape,$($name.Length)" } else { "$($name.Length)" }
        $value = $property.Value
        if ($value.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
            Add-JsonObjectEntry -State $State -Element $value -Prefix $path -Shape $shape
        } elseif ($value.ValueKind -eq [System.Text.Json.JsonValueKind]::Array -and (Test-JsonNested -Element $value)) {
            $State.Skipped.Add($path)
        } else {
            $State.Entries.Add([pscustomobject]@{ Name = $path; Shape = $shape; Element = $value })
        }
    }
}

function Get-JsonRecordProperty {
    <#
    .SYNOPSIS
        Walks one record object (design D3): returns @{ Entries (list of
        @{ Name; Shape; Element } in document order: path fields, first
        occurrence); Skipped (paths of arrays of objects or arrays);
        Duplicates (paths of keys seen more than once in one object);
        EmptyName }. Names are trimmed; duplicates compare case-sensitively.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [System.Text.Json.JsonElement] $Element)

    $state = [pscustomobject]@{
        Entries    = [System.Collections.Generic.List[object]]::new()
        Skipped    = [System.Collections.Generic.List[string]]::new()
        Duplicates = [System.Collections.Generic.List[string]]::new()
        EmptyName  = $false
    }
    Add-JsonObjectEntry -State $state -Element $Element -Prefix '' -Shape ''
    $state
}

function Read-JsonDocumentRecord {
    <#
    .SYNOPSIS
        Shared JSON implementation. With -InfoOnly it returns the source info
        (field union and the skipped paths with their record counts); otherwise
        it emits one record per element of the record array.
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
        # occurrence (a name formed in two ways stops the read, design D4),
        # and per skipped path the number of records it is in.
        $fieldNames = [System.Collections.Generic.List[string]]::new()
        $index = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
        $skippedCount = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
        $walked = [System.Collections.Generic.List[object]]::new()
        foreach ($element in $selected.Array.EnumerateArray()) {
            if ($element.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { $walked.Add($null); continue }
            $properties = Get-JsonRecordProperty -Element $element
            $walked.Add($properties)
            foreach ($entry in $properties.Entries) {
                if (Register-SourceFieldPath -Index $index -Name $entry.Name -Shape $entry.Shape -Source $source) { $fieldNames.Add($entry.Name) }
            }
            foreach ($skipped in $properties.Skipped) { $skippedCount[$skipped] = 1 + [int] $skippedCount[$skipped] }
        }
        $names = @(Assert-UniqueSourceFieldName -Name ([string[]] $fieldNames.ToArray()) -Source $source)

        if ($InfoOnly) {
            $skipped = @(foreach ($name in $skippedCount.Keys) { [pscustomobject]@{ Name = $name; Records = [int] $skippedCount[$name] } })
            return [pscustomobject]@{
                FieldNames = [string[]] $names
                Details    = [ordered]@{ recordPath = $selected.Path; records = $walked.Count; skippedNested = $skipped }
            }
        }

        $position = 0
        foreach ($element in $selected.Array.EnumerateArray()) {
            $jsonPath = "$($selected.Path)[$position]"
            $record = New-SourceRecord -Source $source -Display "$source, $jsonPath" -Parts ([ordered]@{ path = $jsonPath; index = $position })
            $properties = $walked[$position]
            $position++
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
            foreach ($skipped in $properties.Skipped) {
                # Content skipped here where other records deliver a field
                # would silently lose this record's value (design D5).
                if (Test-SourcePathDelivered -Path $skipped -FieldName $names) {
                    Add-SourceRecordIssue -Record $record -Field $skipped -Code 'read-value-nested' `
                        -Message "The property '$skipped' holds an array of objects or arrays in this record; only values and lists of values can be imported."
                }
            }
            foreach ($entry in $properties.Entries) {
                $name = $entry.Name
                $value = $entry.Element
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
