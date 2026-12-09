BeforeDiscovery {
    # Used in -ForEach data, which Pester evaluates at discovery time.
    $registerList = 'a1b2c3d4-0000-4000-8000-000000000001'
    $termSet = 'b2c3d4e5-0000-4000-8000-000000000002'
    $termStore = 'c3d4e5f6-0000-4000-8000-000000000003'
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = 'https://contoso.sharepoint.com/sites/projects'
    $script:registerList = 'a1b2c3d4-0000-4000-8000-000000000001'
    $script:termSet = 'b2c3d4e5-0000-4000-8000-000000000002'
    $script:termStore = 'c3d4e5f6-0000-4000-8000-000000000003'

    function ConvertTo-Descriptor($Field) {
        & (Get-Module SPListImport) { param($F) ConvertTo-ImportFieldDescriptor -Field $F } $Field
    }

    function New-TaxonomyXml([string] $Type, [string] $Name, [string] $Mult = 'FALSE') {
        @"
<Field Type="$Type" Name="$Name" DisplayName="$Name" Mult="$Mult" ShowField="Term1033">
  <Customization><ArrayOfProperty>
    <Property><Name>SspId</Name><Value xmlns:q1="http://www.w3.org/2001/XMLSchema" p4:type="q1:string" xmlns:p4="http://www.w3.org/2001/XMLSchema-instance">$script:termStore</Value></Property>
    <Property><Name>TermSetId</Name><Value xmlns:q2="http://www.w3.org/2001/XMLSchema" p4:type="q2:string" xmlns:p4="http://www.w3.org/2001/XMLSchema-instance">$script:termSet</Value></Property>
    <Property><Name>AnchorId</Name><Value xmlns:q3="http://www.w3.org/2001/XMLSchema" p4:type="q3:string" xmlns:p4="http://www.w3.org/2001/XMLSchema-instance">00000000-0000-0000-0000-000000000000</Value></Property>
  </ArrayOfProperty></Customization>
</Field>
"@
    }

    function New-TestContext([hashtable] $Bound = @{}) {
        $bound = @{ SiteUrl = $script:siteUrl; List = 'Projects' } + $Bound
        $options = & (Get-Module SPListImport) { param($B) Get-ImportOption -BoundParameters $B } $bound
        @{ Options = $options; Connection = (New-PnPMockConnection -Url $script:siteUrl); Schema = $null }
    }
}

Describe 'Field descriptors' {
    It 'describes a <Type> field' -ForEach @(
        @{ Type = 'Text'; Field = { New-PnPMockField -InternalName 'Title' -Title 'Title' -Type 'Text' -Required -Indexed -EnforceUniqueValues `
                    -SchemaXml '<Field Type="Text" Name="Title" MaxLength="120" />' }
            Expected = @{ InternalName = 'Title'; Type = 'Text'; Required = $true; MaxLength = 120; Indexed = $true; EnforceUniqueValues = $true; AllowMultipleValues = $null } }
        @{ Type = 'Note'; Field = { New-PnPMockField -InternalName 'Notes' -Type 'Note' -SchemaXml '<Field Type="Note" Name="Notes" RichText="TRUE" NumLines="6" />' }
            Expected = @{ Type = 'Note'; RichText = $true; MaxLength = $null } }
        @{ Type = 'Number'; Field = { New-PnPMockField -InternalName 'Progress' -Type 'Number' -SchemaXml '<Field Type="Number" Name="Progress" Min="0" Max="1" Percentage="TRUE" />' }
            Expected = @{ Type = 'Number'; MinimumValue = [decimal] 0; MaximumValue = [decimal] 1; ShowAsPercentage = $true } }
        @{ Type = 'Currency'; Field = { New-PnPMockField -InternalName 'Budget' -Type 'Currency' -SchemaXml '<Field Type="Currency" Name="Budget" Min="0" LCID="1031" />' }
            Expected = @{ Type = 'Currency'; MinimumValue = [decimal] 0; MaximumValue = $null; ShowAsPercentage = $null } }
        @{ Type = 'Boolean'; Field = { New-PnPMockField -InternalName 'Active' -Type 'Boolean' -DefaultValue '1' }
            Expected = @{ Type = 'Boolean'; DefaultValue = '1'; Choices = $null } }
        @{ Type = 'DateTime'; Field = { New-PnPMockField -InternalName 'DueDate' -Type 'DateTime' -SchemaXml '<Field Type="DateTime" Name="DueDate" Format="DateOnly" />' }
            Expected = @{ Type = 'DateTime'; DateOnly = $true } }
        @{ Type = 'Choice'; Field = { New-PnPMockField -InternalName 'Status' -Type 'Choice' -Required `
                    -SchemaXml '<Field Type="Choice" Name="Status" FillInChoice="FALSE"><CHOICES><CHOICE>Open</CHOICE><CHOICE>Closed</CHOICE></CHOICES></Field>' }
            Expected = @{ InternalName = 'Status'; Type = 'Choice'; Required = $true; Choices = @('Open', 'Closed'); FillInChoice = $false; AllowMultipleValues = $false } }
        @{ Type = 'MultiChoice'; Field = { New-PnPMockField -InternalName 'Tags' -Type 'MultiChoice' `
                    -SchemaXml '<Field Type="MultiChoice" Name="Tags" FillInChoice="TRUE"><CHOICES><CHOICE>A</CHOICE><CHOICE>B</CHOICE></CHOICES></Field>' }
            Expected = @{ Type = 'MultiChoice'; Choices = @('A', 'B'); FillInChoice = $true; AllowMultipleValues = $true } }
        @{ Type = 'User'; Field = { New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" List="UserInfo" UserSelectionMode="PeopleOnly" UserSelectionScope="0" />' }
            Expected = @{ Type = 'User'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0; AllowMultipleValues = $false; LookupList = $null } }
        @{ Type = 'UserMulti'; Field = { New-PnPMockField -InternalName 'Team' -Type 'UserMulti' -SchemaXml '<Field Type="UserMulti" Name="Team" List="UserInfo" Mult="TRUE" UserSelectionMode="1" UserSelectionScope="7" />' }
            Expected = @{ Type = 'UserMulti'; UserSelectionMode = 'PeopleAndGroups'; UserSelectionGroup = 7; AllowMultipleValues = $true } }
        @{ Type = 'Lookup'; Field = { New-PnPMockField -InternalName 'Customer' -Type 'Lookup' -SchemaXml "<Field Type=`"Lookup`" Name=`"Customer`" List=`"{$($script:registerList.ToUpper())}`" ShowField=`"Title`" />" }
            Expected = @{ Type = 'Lookup'; LookupList = $registerList; LookupField = 'Title'; AllowMultipleValues = $false } }
        @{ Type = 'LookupMulti'; Field = { New-PnPMockField -InternalName 'Projects' -Type 'LookupMulti' -SchemaXml "<Field Type=`"LookupMulti`" Name=`"Projects`" List=`"{$($script:registerList)}`" ShowField=`"Title`" Mult=`"TRUE`" />" }
            Expected = @{ Type = 'LookupMulti'; AllowMultipleValues = $true; LookupList = $registerList; LookupField = 'Title' } }
        @{ Type = 'URL'; Field = { New-PnPMockField -InternalName 'Link' -Type 'URL' -SchemaXml '<Field Type="URL" Name="Link" Format="Hyperlink" />' }
            Expected = @{ Type = 'URL'; DateOnly = $null; AllowMultipleValues = $null } }
        @{ Type = 'TaxonomyFieldType'; Field = { New-PnPMockField -InternalName 'Region' -Type 'TaxonomyFieldType' -SchemaXml (New-TaxonomyXml 'TaxonomyFieldType' 'Region') }
            Expected = @{ Type = 'TaxonomyFieldType'; TermSetId = $termSet; TermStoreId = $termStore; AnchorId = $null; AllowMultipleValues = $false } }
        @{ Type = 'TaxonomyFieldTypeMulti'; Field = { New-PnPMockField -InternalName 'Topics' -Type 'TaxonomyFieldTypeMulti' -SchemaXml (New-TaxonomyXml 'TaxonomyFieldTypeMulti' 'Topics' 'TRUE') }
            Expected = @{ Type = 'TaxonomyFieldTypeMulti'; TermSetId = $termSet; AllowMultipleValues = $true } }
    ) {
        $descriptor = ConvertTo-Descriptor (& $Field)

        $descriptor.PSObject.TypeNames | Should -Contain 'SPListImport.FieldDescriptor'
        foreach ($name in $Expected.Keys) {
            if ($null -eq $Expected[$name]) {
                $descriptor.$name | Should -BeNullOrEmpty -Because $name
            } else {
                $descriptor.$name | Should -Be $Expected[$name] -Because $name
            }
        }
        $descriptor.Writable | Should -BeTrue
        $descriptor.ExclusionReason | Should -BeNullOrEmpty
    }

    It 'gives every descriptor the same properties, holding only plain values' {
        $descriptor = ConvertTo-Descriptor (New-PnPMockField -InternalName 'Title' -Type 'Text')
        $names = @($descriptor.PSObject.Properties.Name)
        $names | Should -Be (InModuleScope SPListImport { $script:FieldDescriptorProperties })
        foreach ($property in $descriptor.PSObject.Properties) {
            if ($null -ne $property.Value) {
                $property.Value.GetType().Namespace | Should -Not -BeLike 'Microsoft.SharePoint*' -Because $property.Name
            }
        }
        { $descriptor | ConvertTo-Json -Depth 3 } | Should -Not -Throw
    }
}

Describe 'Exclusion rules' {
    It 'excludes <InternalName> as <Reason>' -ForEach @(
        @{ InternalName = 'Created'; Type = 'DateTime'; ReadOnly = $true; Hidden = $false; Reason = 'read-only' }
        @{ InternalName = 'Secret'; Type = 'Text'; ReadOnly = $false; Hidden = $true; Reason = 'hidden' }
        @{ InternalName = 'ContentType'; Type = 'Computed'; ReadOnly = $false; Hidden = $false; Reason = 'system-field' }
        @{ InternalName = 'Modified'; Type = 'DateTime'; ReadOnly = $false; Hidden = $false; Reason = 'system-field' }
        @{ InternalName = 'DaysOpen'; Type = 'Calculated'; ReadOnly = $false; Hidden = $false; Reason = 'computed-type' }
        @{ InternalName = 'Attachments'; Type = 'Attachments'; ReadOnly = $false; Hidden = $false; Reason = 'computed-type' }
        @{ InternalName = 'UniqueRef'; Type = 'Guid'; ReadOnly = $false; Hidden = $false; Reason = 'computed-type' }
    ) {
        $descriptor = ConvertTo-Descriptor (New-PnPMockField -InternalName $InternalName -Type $Type -ReadOnly:$ReadOnly -Hidden:$Hidden)
        $descriptor.Writable | Should -BeFalse
        $descriptor.ExclusionReason | Should -Be $Reason
    }

    It 'uses the first matching rule: read-only before hidden before system field before computed type' {
        $all = ConvertTo-Descriptor (New-PnPMockField -InternalName 'ID' -Type 'Counter' -ReadOnly -Hidden)
        $all.ExclusionReason | Should -Be 'read-only'
        $hiddenSystem = ConvertTo-Descriptor (New-PnPMockField -InternalName 'Author' -Type 'User' -Hidden)
        $hiddenSystem.ExclusionReason | Should -Be 'hidden'
        $systemComputed = ConvertTo-Descriptor (New-PnPMockField -InternalName 'ContentType' -Type 'Computed')
        $systemComputed.ExclusionReason | Should -Be 'system-field'
    }

    It 'reads the rules from ExcludedFields.psd1' {
        $rules = InModuleScope SPListImport { $script:ExcludedFieldRules }
        $rules.SystemFields | Should -Be @('ID', 'Created', 'Modified', 'Author', 'Editor', 'ContentType')
        $rules.ComputedTypes | Should -Be @('Computed', 'Calculated', 'Counter', 'File', 'Attachments', 'ContentTypeId', 'Guid')
    }
}

Describe 'Supported classification' {
    AfterEach {
        InModuleScope SPListImport { Unregister-ImportValueConverter -Type 'Location' }
    }

    It 'asks the converter registry, so registering a converter makes a type supported' {
        $field = New-PnPMockField -InternalName 'Site' -Type 'Location'
        (ConvertTo-Descriptor $field).Supported | Should -BeFalse

        InModuleScope SPListImport { Register-ImportValueConverter -Type 'Location' -Converter { param($Value) $Value } }
        (ConvertTo-Descriptor $field).Supported | Should -BeTrue
    }
}

Describe 'Site time zone' {
    It 'maps SharePoint time zone <Id> to <WindowsId>' -ForEach @(
        @{ Id = 4; Bias = -60; WindowsId = 'W. Europe Standard Time' }
        @{ Id = 13; Bias = 480; WindowsId = 'Pacific Standard Time' }
        @{ Id = 23; Bias = -330; WindowsId = 'India Standard Time' }   # legacy IANA alias on some systems
        @{ Id = 93; Bias = 0; WindowsId = 'UTC' }
    ) {
        $zone = InModuleScope SPListImport -Parameters @{ I = $Id; B = $Bias } {
            Get-ImportSiteTimeZone -TimeZone ([pscustomobject]@{ Id = $I; Description = 'x'; Information = [pscustomobject]@{ Bias = $B } }) -SiteUrl 'https://contoso.sharepoint.com/sites/p'
        }
        $zone.WindowsId | Should -Be $WindowsId
        $zone.TimeZoneInfo | Should -BeOfType ([TimeZoneInfo])
        $zone.TimeZoneInfo.BaseUtcOffset.TotalMinutes | Should -Be (-$Bias)
    }

    It 'resolves every Windows ID in the table on this platform' {
        $unresolved = InModuleScope SPListImport {
            foreach ($id in $script:SiteTimeZoneData.WindowsIds.Keys) {
                $windowsId = $script:SiteTimeZoneData.WindowsIds[$id]
                if (-not (Resolve-ImportTimeZoneInfo -WindowsId $windowsId)) { "$id=$windowsId" }
            }
        }
        $unresolved | Should -BeNullOrEmpty
    }

    It 'stops when the mapped zone does not match the bias SharePoint reports' {
        { InModuleScope SPListImport {
                Get-ImportSiteTimeZone -TimeZone ([pscustomobject]@{ Id = 4; Description = 'x'; Information = [pscustomobject]@{ Bias = 300 } }) -SiteUrl 'https://contoso.sharepoint.com/sites/p'
            } } | Should -Throw -ErrorId 'SPListImport.SiteTimeZoneMismatch'
    }

    It 'stops on an unknown SharePoint time zone ID' {
        { InModuleScope SPListImport {
                Get-ImportSiteTimeZone -TimeZone ([pscustomobject]@{ Id = 52; Description = 'unknown'; Information = $null }) -SiteUrl 'https://contoso.sharepoint.com/sites/p'
            } } | Should -Throw -ErrorId 'SPListImport.SiteTimeZoneUnknown'
    }
}

Describe 'Schema discovery stage' {
    BeforeAll {
        # 12 fields: 7 writable (one of type Location, without converter), 5 excluded.
        $script:twelveFields = @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Status' -Type 'Choice' -Required -SchemaXml '<Field Type="Choice" Name="Status"><CHOICES><CHOICE>Open</CHOICE><CHOICE>Closed</CHOICE></CHOICES></Field>'
            New-PnPMockField -InternalName 'DueDate' -Title 'Due Date' -Type 'DateTime'
            New-PnPMockField -InternalName 'Owner' -Type 'User'
            New-PnPMockField -InternalName 'Budget' -Type 'Currency'
            New-PnPMockField -InternalName 'Notes' -Type 'Note'
            New-PnPMockField -InternalName 'Site' -Title 'Project Site' -Type 'Location'
            New-PnPMockField -InternalName 'ID' -Type 'Counter' -ReadOnly
            New-PnPMockField -InternalName 'Created' -Type 'DateTime' -ReadOnly
            New-PnPMockField -InternalName 'Author' -Title 'Created By' -Type 'User' -ReadOnly
            New-PnPMockField -InternalName 'DaysOpen' -Title 'Days Open' -Type 'Calculated'
            New-PnPMockField -InternalName '_ModerationStatus' -Title 'Approval Status' -Type 'ModStat' -Hidden
        )
        InModuleScope SPListImport {
            foreach ($type in 'Text', 'Choice', 'DateTime', 'User', 'Currency', 'Note') {
                Register-ImportValueConverter -Type $type -Converter { param($Value) $Value }
            }
        }
    }

    AfterAll {
        InModuleScope SPListImport {
            foreach ($type in 'Text', 'Choice', 'DateTime', 'User', 'Currency', 'Note') { Unregister-ImportValueConverter -Type $type }
        }
    }

    It 'shows all 12 fields in the dry run, 7 writable, with a reason for each of the other 5, and lists the unsupported one' {
        Register-PnPMock -Field $twelveFields
        $context = New-TestContext
        $information = & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 6>&1 3>$null
        $lines = @($information | ForEach-Object { "$($_.MessageData)" })

        $lines[0] | Should -Be "Fields of list 'Projects': 12 total, 7 writable."
        $fieldLines = @($lines | Select-Object -Skip 1 -First 12)
        $fieldLines.Count | Should -Be 12
        @($fieldLines | Where-Object { $_ -match ' - writable' }).Count | Should -Be 7
        $excluded = @($fieldLines | Where-Object { $_ -match ' - excluded: ' })
        $excluded.Count | Should -Be 5
        $excluded | Where-Object { $_.Contains('[DaysOpen]') } | Should -BeLike '*excluded: computed-type (Calculated)*'
        $excluded | Where-Object { $_.Contains('[Created]') } | Should -BeLike '*excluded: read-only*'
        $excluded | Where-Object { $_.Contains('[_ModerationStatus]') } | Should -BeLike '*excluded: hidden*'
        $fieldLines | Where-Object { $_.Contains('[Title]') } | Should -Be '  Title [Title] Text, required - writable'
        $fieldLines | Where-Object { $_.Contains('[Site]') } | Should -Be '  Project Site [Site] Location, optional - writable, unsupported type'
        $lines[13] | Should -BeLike 'Unsupported writable fields*: 1'
        $lines[14] | Should -Be '  Project Site [Site] Location'

        $context.Schema.Fields.Count | Should -Be 12
        @($context.Schema.Fields | Where-Object Writable).Count | Should -Be 7
        $context.Schema.List.Title | Should -Be 'Projects'
        $context.Schema.TimeZone.WindowsId | Should -Be 'W. Europe Standard Time'
        $context.Schema.CanAddItems | Should -BeTrue
    }

    It 'shows no field overview on a real import' {
        Register-PnPMock -Field $twelveFields
        $context = New-TestContext @{ Execute = [switch] $true }
        $information = @(& (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 6>&1 3>$null)
        $information.Count | Should -Be 0
        $context.Schema.Fields.Count | Should -Be 12
    }

    It 'reads the schema anew on every run (no cache between runs)' {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text')
        $first = New-TestContext
        & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $first 6>$null 3>$null

        Register-PnPMock -Field @((New-PnPMockField -InternalName 'Title' -Type 'Text'), (New-PnPMockField -InternalName 'Added' -Type 'Text'))
        $second = New-TestContext
        & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $second 6>$null 3>$null

        $first.Schema.Fields.Count | Should -Be 1
        $second.Schema.Fields.InternalName | Should -Contain 'Added'
        # One Get-PnPField call per run.
        Should -Invoke -ModuleName SPListImport Get-PnPField -Times 2 -Exactly
    }

    It 'calls only read cmdlets: no field, list, content type or view changes' {
        Register-PnPMock -Field $twelveFields
        $context = New-TestContext
        & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 6>$null 3>$null

        (Get-PnPMockCall).Command | Sort-Object -Unique | Should -Be @('Get-PnPField', 'Get-PnPList', 'Get-PnPWeb')
        foreach ($command in 'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'Set-PnPList',
            'Add-PnPContentType', 'Add-PnPContentTypeToList', 'Add-PnPView', 'Set-PnPView') {
            Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly
        }
    }

    It 'records a call to a schema-changing cmdlet, so the check above can fail' {
        Register-PnPMock
        & (Get-Module SPListImport) { Set-PnPList -Identity 'Projects' -Title 'Changed' }
        (Get-PnPMockCall).Command | Should -Contain 'Set-PnPList'
    }
}
