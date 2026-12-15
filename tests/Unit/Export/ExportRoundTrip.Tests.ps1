# Round trip (list-export "Round-trip value forms"): a list with every
# supported field type is exported to CSV, XLSX and JSON, and each file is
# imported as a dry run with the same mocked schema. Every column maps to
# its own field, and every converted value equals the item's value.
# Every SharePoint write cmdlet is mocked to throw. Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'
    $script:termSetId = '5c1a2b3d-1111-4a6b-8c7d-000000000001'
    $script:lookupListId = '5c1a2b3d-2222-4a6b-8c7d-000000000002'

    function New-Term([string] $Name, [string] $Id, [object[]] $Children = @()) {
        [pscustomobject]@{
            Id = [guid] $Id; Name = $Name; Labels = @([pscustomobject]@{ Value = $Name })
            IsDeprecated = $false; IsAvailableForTagging = $true; Terms = $Children
        }
    }
    $script:TermTree = @(
        New-Term 'Europe' '00000000-0000-0000-0000-0000000000e1' -Children @(
            New-Term 'Germany' '00000000-0000-0000-0000-0000000000e2' -Children @(
                New-Term 'Berlin' '00000000-0000-0000-0000-0000000000e3'
            )
            New-Term 'France' '00000000-0000-0000-0000-0000000000e4'
        )
    )
    $taxonomyXml = {
        param([string] $Type, [string] $Name)
        "<Field Type=`"$Type`" Name=`"$Name`" ShowField=`"Term1033`"><Customization><ArrayOfProperty>" +
        "<Property><Name>TermSetId</Name><Value>$script:termSetId</Value></Property></ArrayOfProperty></Customization></Field>"
    }

    $script:Fields = @(
        New-PnPMockField -InternalName 'ID' -Type 'Counter' -ReadOnly
        New-PnPMockField -InternalName 'Title' -Title 'Project name' -Type 'Text' -Required
        New-PnPMockField -InternalName 'Budget' -Type 'Currency'
        New-PnPMockField -InternalName 'Progress' -Type 'Number'
        New-PnPMockField -InternalName 'Seats' -Type 'Integer'
        New-PnPMockField -InternalName 'Active' -Type 'Boolean'
        New-PnPMockField -InternalName 'Due' -Type 'DateTime' -SchemaXml '<Field Type="DateTime" Name="Due" Format="DateOnly" />'
        New-PnPMockField -InternalName 'Start' -Type 'DateTime' -SchemaXml '<Field Type="DateTime" Name="Start" Format="DateTime" />'
        New-PnPMockField -InternalName 'Status' -Type 'Choice' -SchemaXml '<Field Type="Choice" Name="Status"><CHOICES><CHOICE>Open</CHOICE><CHOICE>Done</CHOICE></CHOICES></Field>'
        New-PnPMockField -InternalName 'Colors' -Type 'MultiChoice' -SchemaXml '<Field Type="MultiChoice" Name="Colors"><CHOICES><CHOICE>Red</CHOICE><CHOICE>Blue</CHOICE></CHOICES></Field>'
        New-PnPMockField -InternalName 'Plain' -Title 'Remarks' -Type 'Note' -SchemaXml '<Field Type="Note" Name="Plain" RichText="FALSE" />'
        New-PnPMockField -InternalName 'Link' -Type 'URL'
        New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" UserSelectionMode="PeopleOnly" />'
        New-PnPMockField -InternalName 'Team' -Type 'UserMulti' -SchemaXml '<Field Type="UserMulti" Name="Team" Mult="TRUE" UserSelectionMode="PeopleAndGroups" />'
        New-PnPMockField -InternalName 'Parent' -Type 'Lookup' -SchemaXml "<Field Type=`"Lookup`" Name=`"Parent`" List=`"{$script:lookupListId}`" ShowField=`"Title`" />"
        New-PnPMockField -InternalName 'Related' -Type 'LookupMulti' -SchemaXml "<Field Type=`"LookupMulti`" Name=`"Related`" Mult=`"TRUE`" List=`"{$script:lookupListId}`" ShowField=`"Title`" />"
        New-PnPMockField -InternalName 'Location' -Type 'TaxonomyFieldType' -SchemaXml (& $taxonomyXml 'TaxonomyFieldType' 'Location')
        New-PnPMockField -InternalName 'Regions' -Type 'TaxonomyFieldTypeMulti' -SchemaXml (& $taxonomyXml 'TaxonomyFieldTypeMulti' 'Regions')
        New-PnPMockField -InternalName 'Modified' -Type 'DateTime' -ReadOnly
    )

    function New-Utc([string] $Text) { [datetime]::SpecifyKind([datetime]::Parse($Text, [cultureinfo]::InvariantCulture), 'Utc') }
    function New-Item([int] $Id, [hashtable] $Values) {
        $fieldValues = @{ ID = $Id; FSObjType = '0'; Modified = (New-Utc '2024-06-01T10:00:00') }
        foreach ($key in $Values.Keys) { $fieldValues[$key] = $Values[$key] }
        [pscustomobject]@{ Id = $Id; FieldValues = $fieldValues }
    }
    $person = { param($Id, $Name, $Email) [pscustomobject]@{ LookupId = $Id; LookupValue = $Name; Email = $Email } }
    $lookup = { param($Id, $Label) [pscustomobject]@{ LookupId = $Id; LookupValue = $Label } }
    $term = { param($Guid, $Label) [pscustomobject]@{ Label = $Label; TermGuid = $Guid; WssId = 1 } }

    $script:Items = @(
        New-Item 1 @{
            Title = 'Alpha'; Budget = [double] 1234.5; Progress = [double] 0.25; Seats = 12; Active = $true
            Due = New-Utc '2024-02-29T23:00:00'; Start = New-Utc '2024-03-01T08:30:00'
            Status = 'Open'; Colors = [string[]] @('Red', 'Blue'); Plain = "Line 1`nLine 2, with a comma"
            Link = [pscustomobject]@{ Url = 'https://contoso.example.com/a'; Description = 'Site A' }
            Owner = & $person 11 'Adele Vance' 'adele.vance@contoso.example.com'
            Team = @((& $person 12 'Alex Wilber' ''), (& $person 30 'PMO Members' ''))
            Parent = & $lookup 1 'Alpha'
            Related = @((& $lookup 1 'Alpha'), (& $lookup 2 'Beta'))
            Location = & $term '00000000-0000-0000-0000-0000000000e3' 'Berlin'
            Regions = @((& $term '00000000-0000-0000-0000-0000000000e2' 'Germany'), (& $term '00000000-0000-0000-0000-0000000000e4' 'France'))
        }
        New-Item 2 @{
            Title = 'Beta "quoted"'; Budget = [double] -0.1; Seats = 0; Active = $false
            Start = New-Utc '2024-10-27T01:30:00'; Status = 'Done'; Colors = [string[]] @('Blue')
            Link = [pscustomobject]@{ Url = 'https://contoso.example.com/b'; Description = 'https://contoso.example.com/b' }
            Owner = & $person 12 'Alex Wilber' ''
            Related = @(& $lookup 2 'Beta')
        }
    )

    # The converted value the importer must produce for each field of an item.
    $script:Expected = @{
        1 = @{
            Title = 'Alpha'; Budget = 1234.5; Progress = 0.25; Seats = 12; Active = $true
            Due = '2024-02-29T23:00:00Z'; Start = '2024-03-01T08:30:00Z'; Status = 'Open'; Colors = @('Red', 'Blue')
            Plain = "Line 1`nLine 2, with a comma"; Link = 'https://contoso.example.com/a, Site A'
            Owner = 11; Team = @(12, 30); Parent = 1; Related = @(1, 2)
            Location = '00000000-0000-0000-0000-0000000000e3'
            Regions = @('00000000-0000-0000-0000-0000000000e2', '00000000-0000-0000-0000-0000000000e4')
        }
        2 = @{
            Title = 'Beta "quoted"'; Budget = -0.1; Seats = 0; Active = $false
            Start = '2024-10-27T01:30:00Z'; Status = 'Done'; Colors = @('Blue')
            Link = 'https://contoso.example.com/b, https://contoso.example.com/b'
            Owner = 12; Related = @(2)
        }
    }

    # A ListPipeBind has no public ID: read its private field (test only).
    function Get-PipeBindId($PipeBind) {
        if ($null -eq $PipeBind) { return '' }
        $field = $PipeBind.GetType().GetField('_id', [System.Reflection.BindingFlags] 'NonPublic, Instance')
        if ($field) { "$($field.GetValue($PipeBind))" } else { '' }
    }

    function Register-RoundTripMock {
        # Own mocks instead of Register-PnPMock: a command mocked twice loses
        # its bound parameters in the second mock, and these mocks answer by
        # list and field.
        Clear-PnPMockCall
        $script:Connection = New-PnPMockConnection -Url $script:siteUrl
        Mock -ModuleName SPListImport Get-PnPConnection { $script:Connection }
        Mock -ModuleName SPListImport Connect-PnPOnline { throw 'The test must reuse the current connection.' }
        Mock -ModuleName SPListImport Get-PnPWeb {
            [pscustomobject]@{ Title = 'PMO'; RegionalSettings = [pscustomobject]@{ TimeZone = [pscustomobject]@{
                        Id = 4; Description = '(UTC+01:00) Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna'
                        Information = [pscustomobject]@{ Bias = -60 }
                    }
                }
            }
        }
        Mock -ModuleName SPListImport Get-PnPList {
            if ((Get-PipeBindId $Identity) -eq $script:lookupListId) {
                return [pscustomobject]@{ Id = [guid] $script:lookupListId; Title = 'Parents'; ItemCount = 2; BaseType = 'GenericList' }
            }
            [pscustomobject]@{
                Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = 'GenericList'; ItemCount = 2
                EffectiveBasePermissions = New-PnPMockPermission -Kind 'ViewListItems', 'AddListItems', 'EditListItems'
            }
        }
        Mock -ModuleName SPListImport Get-PnPField {
            if ($Identity) { return [pscustomobject]@{ InternalName = 'Title'; TypeAsString = 'Text'; Indexed = $false } }
            $script:Fields
        }
        Mock -ModuleName SPListImport Get-PnPListItem {
            if ((Get-PipeBindId $List) -eq $script:lookupListId) {
                return @(
                    [pscustomobject]@{ Id = 1; FieldValues = @{ ID = 1; Title = 'Alpha' } }
                    [pscustomobject]@{ Id = 2; FieldValues = @{ ID = 2; Title = 'Beta' } }
                )
            }
            $script:Items
        }
        Mock -ModuleName SPListImport Get-PnPUser {
            [pscustomobject]@{ Id = 11; Title = 'Adele Vance'; Email = 'adele.vance@contoso.example.com'; LoginName = 'i:0#.f|membership|adele.vance@contoso.example.com' }
            [pscustomobject]@{ Id = 12; Title = 'Alex Wilber'; Email = ''; LoginName = 'i:0#.f|membership|alex.wilber@contoso.example.com' }
        }
        Mock -ModuleName SPListImport Get-PnPGroup { [pscustomobject]@{ Id = 30; Title = 'PMO Members' } }
        Mock -ModuleName SPListImport Read-ImportTermSetTree { [pscustomobject]@{ Found = $true; Terms = $script:TermTree } }
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'New-PnPBatch', 'Invoke-PnPBatch',
            'New-PnPUser', 'Remove-PnPUser', 'New-PnPGroup', 'Add-PnPGroupMember', 'New-PnPTerm', 'New-PnPTermSet',
            'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'Set-PnPList', 'Add-PnPView', 'Set-PnPView', 'Invoke-PnPSPRestMethod') {
            Mock -ModuleName SPListImport $command ([scriptblock]::Create("throw 'A write cmdlet was called: $command.'"))
        }
    }
}

Describe 'Export and re-import as a dry run (<Format>)' -ForEach @(
    @{ Format = 'csv' }
    @{ Format = 'xlsx' }
    @{ Format = 'json' }
) {
    BeforeAll {
        Register-RoundTripMock
        $script:path = Join-Path $TestDrive "projects.$Format"
        $script:export = Export-SPListData -SiteUrl $siteUrl -List Projects -Path $path 6>$null 3>$null
        $script:import = @(Import-SPListData -Path $path -SiteUrl $siteUrl -List Projects -IncludeDetails 6>$null 3>$null) |
            Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' } | Select-Object -First 1
    }

    It 'exports both items without warnings' {
        $export.ItemCount | Should -Be 2
        @($export.Warnings) | Should -BeNullOrEmpty
    }

    It 'maps every exported column to its own field' {
        foreach ($column in $export.Columns) {
            $mapping = @($import.Mapping | Where-Object SourceField -EQ $column.Header)
            $mapping.Count | Should -Be 1 -Because "the column '$($column.Header)' is in the file"
            $mapping[0].TargetInternalName | Should -BeExactly $column.InternalName
        }
        @($import.MappingIssues) | Should -BeNullOrEmpty
    }

    It 'converts every value back to the item value' {
        $import.Valid | Should -Be 2
        @($import.Records).Count | Should -Be 2
        for ($i = 0; $i -lt 2; $i++) {
            # Records are in source order, and the export orders items by ID.
            $record = $import.Records[$i]
            $id = $i + 1
            $expected = $script:Expected[$id]
            foreach ($name in $expected.Keys) {
                $record.Values[$name] | Should -Be $expected[$name] -Because "item $id, field $name"
            }
            foreach ($name in @($record.Values.Keys | Where-Object { -not $expected.ContainsKey($_) })) {
                $record.Values[$name] | Should -BeNullOrEmpty -Because "item $id has no value in $name"
            }
            @($record.Issues | Where-Object Severity -EQ 'Error') | Should -BeNullOrEmpty
        }
    }
}
