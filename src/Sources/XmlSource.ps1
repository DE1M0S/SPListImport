# XML source adapter (xml-source; change add-xml-source-adapter, V3).
#
# Streams the file with a secure XmlReader (design D1): DTDs are refused, no
# external resource is resolved, comments and processing instructions are
# skipped. Each record element is loaded on its own (ReadSubtree into an
# XElement), so memory stays flat. The field union needs one pass before the
# records are emitted (D2).
#
# Flat-field policy (as JSON, V2): text-only child elements and the record
# element's attributes (as '@name') become fields; repeated text-only
# elements become a list; child elements with child elements of their own are
# nested content, skipped and counted. Names are local names (D3).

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

function Get-XmlRecordContent {
    <#
    .SYNOPSIS
        Splits one record element (D3, D4): returns @{ Values (ordered field
        name -> raw value: string, $null or object[]); Nested (element names) }.
        Throws DuplicateFieldName when two children or attributes share a
        local name but differ in namespace.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Xml.Linq.XElement] $Element,
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Display
    )

    $values = [ordered]@{}
    $nested = [System.Collections.Generic.List[string]]::new()
    $namespaces = @{}
    foreach ($attribute in $Element.Attributes()) {
        if ($attribute.IsNamespaceDeclaration -or $attribute.Name.NamespaceName -eq $script:XsiNamespace) { continue }
        $name = '@' + $attribute.Name.LocalName
        if ($values.Contains($name)) {
            throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
                    -Message "Duplicate field names in '$Source' ($Display): two attributes are named '$($attribute.Name.LocalName)' in different namespaces.")
        }
        $values[$name] = $attribute.Value
    }

    $groups = [ordered]@{}
    foreach ($child in $Element.Elements()) {
        $name = $child.Name.LocalName
        if (-not $groups.Contains($name)) {
            $groups[$name] = [System.Collections.Generic.List[object]]::new()
            $namespaces[$name] = $child.Name.NamespaceName
        } elseif ($namespaces[$name] -cne $child.Name.NamespaceName) {
            throw (New-ImportError -Name 'DuplicateFieldName' -Category InvalidData -TargetObject $Source `
                    -Message "Duplicate field names in '$Source' ($Display): two child elements are named '$name' in different namespaces.")
        }
        $groups[$name].Add($child)
    }
    foreach ($name in $groups.Keys) {
        $children = $groups[$name]
        if (@($children | Where-Object { $_.HasElements }).Count -gt 0) { $nested.Add($name); continue }
        $texts = @(foreach ($child in $children) { if (-not (Test-XmlNil -Element $child)) { $child.Value } })
        $values[$name] = if ($children.Count -eq 1) {
            if ($texts.Count) { $texts[0] } else { $null }
        } else {
            , [object[]] $texts
        }
    }
    [pscustomobject]@{ Values = $values; Nested = $nested }
}

function Get-XmlSourceSummary {
    # Pass 1 (D2): field union in order of first occurrence and, per nested
    # element name, the number of records it occurs in.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    $source = Split-Path -Leaf $Path
    $fieldNames = [System.Collections.Generic.List[string]]::new()
    $known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $nestedCount = [ordered]@{}
    $records = 0
    Get-XmlRecordElement -Path $Path -RecordPath $Options['recordPath'] | ForEach-Object {
        $records++
        $content = Get-XmlRecordContent -Element $_.Element -Source $source -Display "record $($_.Index), line $($_.Line)"
        foreach ($name in $content.Values.Keys) { if ($known.Add($name)) { $fieldNames.Add($name) } }
        foreach ($name in $content.Nested) { $nestedCount[$name] = 1 + [int] $nestedCount[$name] }
    }
    [pscustomobject]@{
        FieldNames = @(Assert-UniqueSourceFieldName -Name ([string[]] $fieldNames.ToArray()) -Source $source)
        Known      = $known
        Nested     = @(foreach ($name in $nestedCount.Keys) { [pscustomobject]@{ Name = $name; Records = [int] $nestedCount[$name] } })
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
    $names = $summary.FieldNames
    $known = $summary.Known
    # Pass 2: emit the records.
    Get-XmlRecordElement -Path $Path -RecordPath $Options['recordPath'] | ForEach-Object {
        $display = "$source, record $($_.Index), line $($_.Line)"
        $record = New-SourceRecord -Source $source -Display $display -Parts ([ordered]@{ record = $_.Index; line = $_.Line })
        foreach ($name in $names) { $record.Fields[$name] = $null }
        $content = Get-XmlRecordContent -Element $_.Element -Source $source -Display "record $($_.Index), line $($_.Line)"
        foreach ($name in $content.Nested) {
            # An element that is a field in other records but nested here
            # would silently lose this record's value.
            if ($known.Contains($name)) {
                Add-SourceRecordIssue -Record $record -Field $name -Code 'read-value-nested' `
                    -Message "The element '$name' has child elements in this record; only text and repeated text elements can be imported."
            }
        }
        foreach ($name in $content.Values.Keys) {
            Set-SourceRecordField -Record $record -Name $name -RawValue $content.Values[$name]
        }
        $record
    }
}
