# Schema discovery (schema-discovery): reads the target list's fields into
# plain field descriptors once per run, classifies them as writable and
# supported, and reads the site's regional time zone.
#
# Only read cmdlets are used: the importer never changes the list schema.

$script:ExcludedFieldRules = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'ExcludedFields.psd1')
$script:SiteTimeZoneData = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'SiteTimeZones.psd1')

# Descriptor properties, in order. Every descriptor has all of them; a
# property that does not apply to the field's type is $null.
$script:FieldDescriptorProperties = @(
    'DisplayName', 'InternalName', 'Type', 'Required', 'ReadOnly', 'Hidden', 'DefaultValue',
    'Choices', 'FillInChoice', 'MaxLength', 'MinimumValue', 'MaximumValue', 'DateOnly',
    'AllowMultipleValues', 'EnforceUniqueValues', 'Indexed', 'LookupList', 'LookupField', 'LookupWebId',
    'UserSelectionMode', 'UserSelectionGroup', 'TermSetId', 'TermStoreId', 'AnchorId',
    'RichText', 'ShowAsPercentage', 'Writable', 'ExclusionReason', 'Supported'
)

function ConvertFrom-SharePointBoolean {
    param([AllowNull()] $Value)
    if ($null -eq $Value -or "$Value" -eq '') { return $null }
    if ($Value -is [bool]) { return $Value }
    "$Value" -in 'TRUE', 'True', 'true', '1'
}

function ConvertFrom-SharePointGuid {
    # '{8b6e...}' -> '8b6e...' (lowercase, no braces); $null for anything else.
    param([AllowNull()] $Value)
    $guid = [guid]::Empty
    if ($Value -and [guid]::TryParse("$Value", [ref] $guid) -and $guid -ne [guid]::Empty) { return $guid.ToString() }
    $null
}

function ConvertFrom-SharePointNumber {
    param([AllowNull()] $Value)
    $number = [decimal] 0
    if ($Value -and [decimal]::TryParse("$Value", [System.Globalization.NumberStyles]::Float,
            [cultureinfo]::InvariantCulture, [ref] $number)) { return $number }
    $null
}

function Get-TaxonomyFieldProperty {
    # Reads <Customization><ArrayOfProperty><Property><Name/><Value/> from SchemaXml.
    param([System.Xml.XmlElement] $Element, [string] $Name)
    foreach ($property in $Element.SelectNodes('Customization/ArrayOfProperty/Property')) {
        $nameNode = $property.SelectSingleNode('Name')
        if ($nameNode -and $nameNode.InnerText -eq $Name) {
            $valueNode = $property.SelectSingleNode('Value')
            if ($valueNode) { return $valueNode.InnerText }
        }
    }
    $null
}

function Get-ImportFieldExclusion {
    # First matching exclusion rule (design D6), or $null when the field is writable.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Descriptor)

    if ($Descriptor.ReadOnly) { return 'read-only' }
    if ($Descriptor.Hidden) { return 'hidden' }
    if ($Descriptor.InternalName -in $script:ExcludedFieldRules.SystemFields) { return 'system-field' }
    if ($Descriptor.Type -in $script:ExcludedFieldRules.ComputedTypes) { return 'computed-type' }
    $null
}

function ConvertTo-ImportFieldDescriptor {
    <#
    .SYNOPSIS
        Builds a plain field descriptor from a SharePoint field (design D5).
        Common properties come from the field object; type-specific ones from
        its SchemaXml, which every field has, typed or not.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field)

    $type = "$(Get-ObjectPropertyValue $Field 'TypeAsString')"
    $element = $null
    $schemaXml = Get-ObjectPropertyValue $Field 'SchemaXml'
    if ($schemaXml) {
        $document = [System.Xml.XmlDocument]::new()
        $document.LoadXml($schemaXml)
        $element = $document.DocumentElement
    }
    $attribute = { param($Name) if ($element -and $element.HasAttribute($Name)) { $element.GetAttribute($Name) } else { $null } }

    $descriptor = [ordered]@{}
    foreach ($name in $script:FieldDescriptorProperties) { $descriptor[$name] = $null }

    $descriptor.DisplayName = Get-ObjectPropertyValue $Field 'Title'
    $descriptor.InternalName = Get-ObjectPropertyValue $Field 'InternalName'
    $descriptor.Type = $type
    $descriptor.Required = [bool] (Get-ObjectPropertyValue $Field 'Required')
    $descriptor.ReadOnly = [bool] (Get-ObjectPropertyValue $Field 'ReadOnlyField')
    $descriptor.Hidden = [bool] (Get-ObjectPropertyValue $Field 'Hidden')
    $descriptor.DefaultValue = Get-ObjectPropertyValue $Field 'DefaultValue'
    $descriptor.EnforceUniqueValues = [bool] (Get-ObjectPropertyValue $Field 'EnforceUniqueValues')
    $descriptor.Indexed = [bool] (Get-ObjectPropertyValue $Field 'Indexed')

    switch -Regex ($type) {
        '^(Choice|MultiChoice)$' {
            $descriptor.Choices = @(if ($element) { $element.SelectNodes('CHOICES/CHOICE') | ForEach-Object { $_.InnerText } })
            $descriptor.FillInChoice = [bool] (ConvertFrom-SharePointBoolean (& $attribute 'FillInChoice'))
        }
        '^Text$' { $descriptor.MaxLength = ConvertFrom-SharePointNumber (& $attribute 'MaxLength') }
        '^Note$' { $descriptor.RichText = [bool] (ConvertFrom-SharePointBoolean (& $attribute 'RichText')) }
        '^(Number|Currency|Integer)$' {
            $descriptor.MinimumValue = ConvertFrom-SharePointNumber (& $attribute 'Min')
            $descriptor.MaximumValue = ConvertFrom-SharePointNumber (& $attribute 'Max')
            if ($type -eq 'Number') {
                $descriptor.ShowAsPercentage = [bool] (ConvertFrom-SharePointBoolean (& $attribute 'Percentage'))
            }
        }
        '^DateTime$' { $descriptor.DateOnly = (& $attribute 'Format') -eq 'DateOnly' }
        '^(Lookup|LookupMulti)$' {
            $descriptor.LookupList = ConvertFrom-SharePointGuid (& $attribute 'List')
            $descriptor.LookupField = & $attribute 'ShowField'
            $descriptor.LookupWebId = ConvertFrom-SharePointGuid (& $attribute 'WebId')
        }
        '^(User|UserMulti)$' {
            $mode = & $attribute 'UserSelectionMode'
            $descriptor.UserSelectionMode = switch ($mode) {
                { $_ -in '0', 'PeopleOnly' } { 'PeopleOnly' }
                { $_ -in '1', 'PeopleAndGroups' } { 'PeopleAndGroups' }
                default { $mode }
            }
            $scope = & $attribute 'UserSelectionScope'
            $descriptor.UserSelectionGroup = if ($scope) { [int] $scope } else { 0 }
        }
        '^(TaxonomyFieldType|TaxonomyFieldTypeMulti)$' {
            if ($element) {
                $descriptor.TermSetId = ConvertFrom-SharePointGuid (Get-TaxonomyFieldProperty $element 'TermSetId')
                $descriptor.TermStoreId = ConvertFrom-SharePointGuid (Get-TaxonomyFieldProperty $element 'SspId')
                $descriptor.AnchorId = ConvertFrom-SharePointGuid (Get-TaxonomyFieldProperty $element 'AnchorId')
            }
        }
    }

    if ($type -match '^(Choice|MultiChoice|Lookup|LookupMulti|User|UserMulti|TaxonomyFieldType|TaxonomyFieldTypeMulti)$') {
        $descriptor.AllowMultipleValues = $type -like '*Multi' -or $type -eq 'MultiChoice' -or
            [bool] (ConvertFrom-SharePointBoolean (& $attribute 'Mult'))
    }

    $descriptor.ExclusionReason = Get-ImportFieldExclusion -Descriptor ([pscustomobject] $descriptor)
    $descriptor.Writable = $null -eq $descriptor.ExclusionReason
    $descriptor.Supported = Test-ImportValueConverter -Type $type

    $descriptor.Insert(0, 'PSTypeName', 'SPListImport.FieldDescriptor')
    [pscustomobject] $descriptor
}

function Resolve-ImportTimeZoneInfo {
    # Finds a TimeZoneInfo by Windows ID, falling back to the canonical IANA
    # name when the system tzdata lacks the legacy name .NET maps to.
    param([Parameter(Mandatory)] [string] $WindowsId)

    try {
        return [TimeZoneInfo]::FindSystemTimeZoneById($WindowsId)
    } catch {
        $ianaId = $null
        if ([TimeZoneInfo]::TryConvertWindowsIdToIanaId($WindowsId, [ref] $ianaId)) {
            $canonical = $script:SiteTimeZoneData.IanaAliases[$ianaId]
            if ($canonical) {
                try { return [TimeZoneInfo]::FindSystemTimeZoneById($canonical) } catch { $null = $_ }
            }
        }
    }
    $null
}

function Get-ImportSiteTimeZone {
    <#
    .SYNOPSIS
        Maps the site's regional time zone to a Windows ID and a TimeZoneInfo.
        Stops when the ID is unknown or the mapped zone's UTC offset differs
        from the bias SharePoint reports.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowNull()] $TimeZone,
        [string] $SiteUrl
    )

    $id = Get-ObjectPropertyValue $TimeZone 'Id'
    $description = Get-ObjectPropertyValue $TimeZone 'Description'
    $windowsId = if ($null -ne $id) { $script:SiteTimeZoneData.WindowsIds[[int] $id] } else { $null }
    $zone = if ($windowsId) { Resolve-ImportTimeZoneInfo -WindowsId $windowsId } else { $null }
    if (-not $zone) {
        throw (New-ImportError -Name 'SiteTimeZoneUnknown' -Category NotImplemented -TargetObject $SiteUrl `
                -Message ("The regional time zone of $SiteUrl (SharePoint ID $id, '$description') cannot be " +
                'mapped to a time zone on this computer, so date-time values could not be interpreted.'))
    }

    $bias = Get-ObjectPropertyValue (Get-ObjectPropertyValue $TimeZone 'Information') 'Bias'
    if ($null -ne $bias -and $zone.BaseUtcOffset.TotalMinutes -ne -[int] $bias) {
        throw (New-ImportError -Name 'SiteTimeZoneMismatch' -Category InvalidData -TargetObject $SiteUrl `
                -Message ("The regional time zone of $SiteUrl (SharePoint ID $id, '$description', UTC offset " +
                "$(-[int] $bias) minutes) does not match its mapping '$windowsId' (UTC offset " +
                "$($zone.BaseUtcOffset.TotalMinutes) minutes). Please report this; dates would be shifted."))
    }

    [pscustomobject]@{
        SharePointId = [int] $id
        Description  = $description
        WindowsId    = $windowsId
        TimeZoneInfo = $zone
    }
}

function Format-ImportFieldOverview {
    # Text lines of the dry-run field overview (all fields) and the
    # unsupported writable fields.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Schema)

    $fields = @($Schema.Fields)
    $writable = @($fields | Where-Object Writable)
    "Fields of list '$($Schema.List.Title)': $($fields.Count) total, $($writable.Count) writable."
    foreach ($field in $fields) {
        $required = if ($field.Required) { 'required' } else { 'optional' }
        $status = if (-not $field.Writable) { "excluded: $($field.ExclusionReason) ($($field.Type))" }
        elseif ($field.Supported) { 'writable' }
        else { 'writable, unsupported type' }
        "  $($field.DisplayName) [$($field.InternalName)] $($field.Type), $required - $status"
    }
    $unsupported = @($writable | Where-Object { -not $_.Supported })
    if ($unsupported.Count -gt 0) {
        "Unsupported writable fields (no converter for the type; values for them cannot be imported): $($unsupported.Count)"
        foreach ($field in $unsupported) { "  $($field.DisplayName) [$($field.InternalName)] $($field.Type)" }
    }
}

function Get-ImportTargetSchema {
    <#
    .SYNOPSIS
        Stage 2b: resolves the list, checks the permissions of the purpose
        (an import's write mode: add and/or edit; an export: view only),
        reads the fields and the site time zone once for this run, into
        $Context.Schema.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        # Import: the write mode's permissions (edit-permission-check).
        # Export: ViewListItems only (list-export D2).
        [ValidateSet('Import', 'Export')] [string] $Purpose = 'Import'
    )

    $options = $Context.Options
    $connection = $Context.Connection
    $siteUrl = if ($connection -and (Get-ObjectPropertyValue $connection 'Url')) { Get-ObjectPropertyValue $connection 'Url' } else { $options.siteUrl }
    $connectionArgument = if ($connection) { @{ Connection = $connection } } else { @{} }

    $list = Resolve-ImportTargetList -List $options.listName -Connection $connection -SiteUrl $siteUrl

    $canAddItems = $null
    $canEditItems = $null
    if ($Purpose -eq 'Export') {
        if (-not (Test-ImportListPermission -List $list -Permission 'ViewListItems')) {
            throw (New-ImportError -Name 'ListAccessDenied' -Category PermissionDenied -TargetObject $options.listName `
                    -Message "The signed-in identity cannot view the items of the list '$($options.listName)' on $siteUrl.")
        }
    } else {
        # The permissions the write mode needs (edit-permission-check D1, D2):
        # insert adds, update edits, upsert does both. Add is checked first.
        $mode = Get-ImportWriteMode -Options $options
        $canAddItems = Test-ImportListPermission -List $list -Permission 'AddListItems'
        if (-not $canAddItems -and $mode -ne 'update') {
            if ($options.run.execute) {
                throw (New-ImportError -Name 'AddPermissionMissing' -Category PermissionDenied -TargetObject $options.listName `
                        -Message "The signed-in identity cannot add items to the list '$($options.listName)' on $siteUrl. Nothing was written.")
            }
            Write-Warning "The signed-in identity cannot add items to the list '$($options.listName)' on $siteUrl. A real import would stop before writing."
        }
        if ($mode -ne 'insert') {
            $canEditItems = Test-ImportListPermission -List $list -Permission 'EditListItems'
            if (-not $canEditItems) {
                $text = "The signed-in identity cannot edit items of the list '$($options.listName)' on $siteUrl. The write mode '$mode' updates existing items."
                if ($options.run.execute) {
                    throw (New-ImportError -Name 'EditPermissionMissing' -Category PermissionDenied -TargetObject $options.listName `
                            -Message "$text Nothing was written.")
                }
                Write-Warning "$text A real import would stop before writing."
            }
        }
    }

    # By list ID: unambiguous, and what a ListPipeBind accepts in every PnP version.
    $fields = @(Get-PnPField -List (Get-ObjectPropertyValue $list 'Id') @connectionArgument -ErrorAction Stop |
            ForEach-Object { ConvertTo-ImportFieldDescriptor -Field $_ })

    $web = Get-PnPWeb -Includes RegionalSettings.TimeZone @connectionArgument -ErrorAction Stop
    $timeZone = Get-ImportSiteTimeZone -TimeZone (Get-ObjectPropertyValue (Get-ObjectPropertyValue $web 'RegionalSettings') 'TimeZone') -SiteUrl $siteUrl

    $Context.Schema = [pscustomobject]@{
        PSTypeName   = 'SPListImport.TargetSchema'
        SiteUrl      = $siteUrl
        List         = [pscustomobject]@{
            Id    = Get-ObjectPropertyValue $list 'Id'
            Title = Get-ObjectPropertyValue $list 'Title'
            ItemCount = [int] (Get-ObjectPropertyValue $list 'ItemCount')
        }
        Fields       = $fields
        TimeZone     = $timeZone
        CanAddItems  = $canAddItems
        CanEditItems = $canEditItems
    }

    if ($Purpose -eq 'Import' -and -not $options.run.execute) {
        foreach ($line in Format-ImportFieldOverview -Schema $Context.Schema) {
            Write-Information $line -Tags 'SPListImport', 'FieldOverview'
        }
    }
}
