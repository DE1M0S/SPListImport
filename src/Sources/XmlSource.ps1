# XML source adapter (xml-source; change add-xml-source-adapter, V3).
#
# Streams the file with a secure XmlReader (design D1): DTDs are refused, no
# external resource is resolved, comments and processing instructions are
# skipped. Each record element is loaded on its own (ReadSubtree into an
# XElement), so memory stays flat. The field union needs one pass before the
# records are emitted (D2).
#
# Field policy (as JSON; change add-nested-field-paths): text-only child
# elements and attributes become fields; elements with child elements are
# flattened into path fields at any depth ('owner.mail', 'owner.@id');
# repeated text-only elements and their attributes become lists; repeated
# elements with child elements, and mixed content, are skipped and counted.
# Names are local names (D3).

$script:XsiNamespace = 'http://www.w3.org/2001/XMLSchema-instance'

function New-XmlSourceReader {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Opens a read-only reader.')]
    [OutputType([System.Xml.XmlReader])]
    param([Parameter(Mandatory)] [string] $Path)
    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.IgnoreComments = $true
    $settings.IgnoreProcessingInstructions = $true
    $settings.CloseInput = $true
    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        [System.Xml.XmlReader]::Create($stream, $settings)
    } catch {
        $stream.Dispose()
        throw
    }
}

function ConvertTo-XmlSourceError {
    # Turns an XmlException into the importer's error (DTD or malformed file).
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param([Parameter(Mandatory)] [System.Exception] $Exception, [Parameter(Mandatory)] [string] $Source)
    $xml = $Exception
    while ($xml -and $xml -isnot [System.Xml.XmlException]) { $xml = $xml.InnerException }
    if (-not $xml) { return $null }
    if ($xml.Message -match '\bDTD\b') {
        return (New-ImportError -Name 'DtdNotSupported' -Category InvalidData -TargetObject $Source -InnerException $xml `
                -Message "'$Source' contains a document type definition (DOCTYPE). DTDs are not supported, for security reasons: remove the DOCTYPE declaration.")
    }
    $where = if ($xml.LineNumber -gt 0) { "line $($xml.LineNumber), position $($xml.LinePosition)" } else { 'unknown position' }
    $reason = ($xml.Message -replace '\s*Line \d+, position \d+\.\s*$', '').Trim()
    New-ImportError -Name 'SourceUnreadable' -Category InvalidData -TargetObject $Source -InnerException $xml `
        -Message "'$Source' is not well-formed XML ($where): $reason"
}

function Get-XmlRecordPathSegment {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowNull()] [AllowEmptyString()] [string] $RecordPath)
    if (-not $RecordPath) { return , @() }
    $segments = $RecordPath.Trim('/').Split('/')
    foreach ($segment in $segments) {
        $valid = $true
        try { $null = [System.Xml.XmlConvert]::VerifyNCName($segment) } catch { $valid = $false }
        if (-not $valid) {
            throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidArgument -TargetObject $RecordPath `
                    -Message "The record path '$RecordPath' is not valid: use element names separated by slashes, starting with the root element, for example export/projects/project.")
        }
    }
    , [string[]] $segments
}

function Get-XmlRecordElement {
    <#
    .SYNOPSIS
        Streams the record elements (design D1, D5): without a record path the
        child elements of the root element, otherwise the elements at the
        slash-separated local-name path from the root. Emits
        @{ Element (XElement); Index (1-based); Line } in document order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [AllowNull()] [AllowEmptyString()] [string] $RecordPath
    )

    $source = Split-Path -Leaf $Path
    $segments = Get-XmlRecordPathSegment -RecordPath $RecordPath
    $targetDepth = if ($segments.Count) { $segments.Count - 1 } else { 1 }
    $names = [string[]]::new($targetDepth + 1)
    $index = 0
    $reader = New-XmlSourceReader -Path $Path
    try {
        try {
            $null = $reader.MoveToContent()
            if ($segments.Count -and $reader.LocalName -cne $segments[0]) {
                throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidData -TargetObject $RecordPath `
                        -Message "The record path '$RecordPath' matches no element in '$source': the root element is <$($reader.LocalName)>, not <$($segments[0])>.")
            }
            while (-not $reader.EOF) {
                if ($reader.NodeType -ne [System.Xml.XmlNodeType]::Element) { $null = $reader.Read(); continue }
                $depth = $reader.Depth
                $names[$depth] = $reader.LocalName
                $onPath = (-not $segments.Count -and $depth -ge 1) -or ($segments.Count -and $reader.LocalName -ceq $segments[$depth])
                if ($depth -eq $targetDepth -and $onPath) {
                    $index++
                    $line = ([System.Xml.IXmlLineInfo] $reader).LineNumber
                    $subtree = $reader.ReadSubtree()
                    try { $element = [System.Xml.Linq.XElement]::Load($subtree) } finally { $subtree.Dispose() }
                    [pscustomobject]@{ Element = $element; Index = $index; Line = $line }
                    $null = $reader.Read()   # past the record's end tag
                } elseif ($depth -lt $targetDepth -and ($depth -eq 0 -or $onPath)) {
                    $null = $reader.Read()   # descend
                } else {
                    $reader.Skip()           # not on the path: skip the whole subtree
                }
            }
        } catch [System.Xml.XmlException] {
            throw (ConvertTo-XmlSourceError -Exception $_.Exception -Source $source)
        }
    } finally {
        $reader.Dispose()
    }
    if ($segments.Count -and $index -eq 0) {
        throw (New-ImportError -Name 'RecordPathInvalid' -Category InvalidData -TargetObject $RecordPath `
                -Message "The record path '$RecordPath' matches no element in '$source'.")
    }
}

function Test-XmlNil {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element)
    $nil = $Element.Attribute([System.Xml.Linq.XName]::Get('nil', $script:XsiNamespace))
    $null -ne $nil -and $nil.Value.Trim() -in 'true', '1'
}

function Get-XmlFieldAttribute {
    # The attributes of an element that become fields, in document order:
    # namespace declarations and XML Schema instance attributes are left out.
    # Throws DuplicateFieldName for one local name in two namespaces.
    [CmdletBinding()]
    [OutputType([System.Xml.Linq.XAttribute])]
    param(
        [Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element,
        [AllowEmptyString()] [string] $Path,
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Display
    )
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($attribute in $Element.Attributes()) {
        if ($attribute.IsNamespaceDeclaration -or $attribute.Name.NamespaceName -eq $script:XsiNamespace) { continue }
        if (-not $seen.Add($attribute.Name.LocalName)) {
            $where = if ($Path) { " of '$Path'" } else { '' }
            throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
                    -Message "Duplicate field names in '$Source' ($Display): two attributes$where are named '$($attribute.Name.LocalName)' in different namespaces.")
        }
        $attribute
    }
}

function Test-XmlMixedContent {
    # $true when an element holds non-whitespace text next to child elements.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element)
    foreach ($node in $Element.Nodes()) {
        if ($node -is [System.Xml.Linq.XText] -and $node.Value.Trim()) { return $true }
    }
    $false
}

function Add-XmlElementContent {
    # One level of the record walk (design D3): adds the attributes and the
    # content of an element to $State, recursing into single elements with
    # child elements with the path as the prefix.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object] $State,
        [Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element,
        [AllowEmptyString()] [string] $Prefix,
        [AllowEmptyString()] [string] $Shape,
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Display
    )

    $join = { param($name) if ($Prefix) { "$Prefix.$name" } else { $name } }
    $joinShape = { param($name) if ($Prefix) { "$Shape,$($name.Length)" } else { "$($name.Length)" } }

    foreach ($attribute in Get-XmlFieldAttribute -Element $Element -Path $Prefix -Source $Source -Display $Display) {
        $name = '@' + $attribute.Name.LocalName
        $State.Entries.Add([pscustomobject]@{ Name = (& $join $name); Shape = (& $joinShape $name); Value = $attribute.Value })
    }

    $groups = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
    $namespaces = @{}
    foreach ($child in $Element.Elements()) {
        $name = $child.Name.LocalName
        if (-not $groups.Contains($name)) {
            $groups[$name] = [System.Collections.Generic.List[object]]::new()
            $namespaces[$name] = $child.Name.NamespaceName
        } elseif ($namespaces[$name] -cne $child.Name.NamespaceName) {
            throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
                    -Message "Duplicate field names in '$Source' ($Display): two child elements are named '$(& $join $name)' in different namespaces.")
        }
        $groups[$name].Add($child)
    }

    foreach ($name in $groups.Keys) {
        $children = $groups[$name]
        $path = & $join $name
        $shape = & $joinShape $name
        if (@($children | Where-Object { $_.HasElements }).Count -gt 0) {
            if ($children.Count -gt 1 -or (Test-XmlMixedContent -Element $children[0])) {
                $State.Skipped.Add($path)
            } else {
                Add-XmlElementContent -State $State -Element $children[0] -Prefix $path -Shape $shape -Source $Source -Display $Display
            }
            continue
        }

        # A text-only element: its attributes first (lists for repeated
        # elements, design D6), then its text.
        if ($children.Count -eq 1) {
            foreach ($attribute in Get-XmlFieldAttribute -Element $children[0] -Path $path -Source $Source -Display $Display) {
                $attributeName = '@' + $attribute.Name.LocalName
                $State.Entries.Add([pscustomobject]@{ Name = "$path.$attributeName"; Shape = "$shape,$($attributeName.Length)"; Value = $attribute.Value })
            }
        } else {
            $lists = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
            foreach ($child in $children) {
                foreach ($attribute in Get-XmlFieldAttribute -Element $child -Path $path -Source $Source -Display $Display) {
                    $attributeName = '@' + $attribute.Name.LocalName
                    if (-not $lists.Contains($attributeName)) { $lists[$attributeName] = [System.Collections.Generic.List[object]]::new() }
                    $lists[$attributeName].Add($attribute.Value)
                }
            }
            foreach ($attributeName in $lists.Keys) {
                $State.Entries.Add([pscustomobject]@{ Name = "$path.$attributeName"; Shape = "$shape,$($attributeName.Length)"; Value = [object[]] $lists[$attributeName].ToArray() })
            }
        }
        $texts = @(foreach ($child in $children) { if (-not (Test-XmlNil -Element $child)) { $child.Value } })
        $value = if ($children.Count -eq 1) {
            if ($texts.Count) { $texts[0] } else { $null }
        } else {
            , [object[]] $texts
        }
        $State.Entries.Add([pscustomobject]@{ Name = $path; Shape = $shape; Value = $value })
    }
}

function Get-XmlRecordContent {
    <#
    .SYNOPSIS
        Walks one record element (design D3): returns @{ Entries (list of
        @{ Name; Shape; Value } in document order, Value a string, $null or
        object[]); Skipped (paths of repeated elements with child elements and
        of mixed content) }. Throws DuplicateFieldName when two children or
        attributes share a local name but differ in namespace.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element,
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Display
    )

    $state = [pscustomobject]@{
        Entries = [System.Collections.Generic.List[object]]::new()
        Skipped = [System.Collections.Generic.List[string]]::new()
    }
    Add-XmlElementContent -State $state -Element $Element -Prefix '' -Shape '' -Source $Source -Display $Display
    $state
}

function Get-XmlSourceSummary {
    # Pass 1 (D2): field union in order of first occurrence (a name formed in
    # two ways stops the read, design D4) and, per skipped path, the number of
    # records it occurs in.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    $source = Split-Path -Leaf $Path
    $fieldNames = [System.Collections.Generic.List[string]]::new()
    $index = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
    $skippedCount = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
    $records = 0
    Get-XmlRecordElement -Path $Path -RecordPath $Options['recordPath'] | ForEach-Object {
        $records++
        $content = Get-XmlRecordContent -Element $_.Element -Source $source -Display "record $($_.Index), line $($_.Line)"
        foreach ($entry in $content.Entries) {
            if (Register-SourceFieldPath -Index $index -Name $entry.Name -Shape $entry.Shape -Source $source) { $fieldNames.Add($entry.Name) }
        }
        foreach ($skipped in $content.Skipped) { $skippedCount[$skipped] = 1 + [int] $skippedCount[$skipped] }
    }
    [pscustomobject]@{
        FieldNames = @(Assert-UniqueSourceFieldName -Name ([string[]] $fieldNames.ToArray()) -Source $source)
        Nested     = @(foreach ($name in $skippedCount.Keys) { [pscustomobject]@{ Name = $name; Records = [int] $skippedCount[$name] } })
        Records    = $records
    }
}

function Get-XmlSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    $summary = Get-XmlSourceSummary -Path $Path -Options $Options
    [pscustomobject]@{
        FieldNames = [string[]] $summary.FieldNames
        Details    = [ordered]@{ recordPath = $Options['recordPath']; records = $summary.Records; skippedNested = $summary.Nested }
    }
}

function Read-XmlSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    $source = Split-Path -Leaf $Path
    $summary = Get-XmlSourceSummary -Path $Path -Options $Options
    $names = [string[]] $summary.FieldNames
    # Pass 2: emit the records.
    Get-XmlRecordElement -Path $Path -RecordPath $Options['recordPath'] | ForEach-Object {
        $display = "$source, record $($_.Index), line $($_.Line)"
        $record = New-SourceRecord -Source $source -Display $display -Parts ([ordered]@{ record = $_.Index; line = $_.Line })
        foreach ($name in $names) { $record.Fields[$name] = $null }
        $content = Get-XmlRecordContent -Element $_.Element -Source $source -Display "record $($_.Index), line $($_.Line)"
        foreach ($skipped in $content.Skipped) {
            # Content skipped here where other records deliver a field would
            # silently lose this record's value (design D5).
            if (Test-SourcePathDelivered -Path $skipped -FieldName $names) {
                Add-SourceRecordIssue -Record $record -Field $skipped -Code 'read-value-nested' `
                    -Message "The element '$skipped' is repeated with child elements, or holds text and child elements, in this record; only text, repeated text elements and single nested elements can be imported."
            }
        }
        foreach ($entry in $content.Entries) {
            Set-SourceRecordField -Record $record -Name $entry.Name -RawValue $entry.Value
        }
        $record
    }
}
