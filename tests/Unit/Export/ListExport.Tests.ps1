# Unit tests for Export-SPListData (list-export) with every PnP cmdlet
# mocked. Fictional data only (contoso.sharepoint.com, example.com).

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

    function New-TaxonomyXml([string] $Type, [string] $Name) {
        @"
<Field Type="$Type" Name="$Name" DisplayName="$Name" ShowField="Term1033">
  <Customization><ArrayOfProperty>
    <Property><Name>TermSetId</Name><Value>$script:termSetId</Value></Property>
  </ArrayOfProperty></Customization>
</Field>
"@
    }

    # Every field type the importer supports, plus read-only fields.
    function New-ExportField {
        @(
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
            New-PnPMockField -InternalName 'Notes' -Type 'Note' -SchemaXml '<Field Type="Note" Name="Notes" RichText="TRUE" />'
            New-PnPMockField -InternalName 'Plain' -Type 'Note' -SchemaXml '<Field Type="Note" Name="Plain" RichText="FALSE" />'
            New-PnPMockField -InternalName 'Link' -Type 'URL'
            New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" UserSelectionMode="PeopleOnly" />'
            New-PnPMockField -InternalName 'Team' -Type 'UserMulti' -SchemaXml '<Field Type="UserMulti" Name="Team" Mult="TRUE" UserSelectionMode="PeopleAndGroups" />'
            New-PnPMockField -InternalName 'Parent' -Type 'Lookup' -SchemaXml "<Field Type=`"Lookup`" Name=`"Parent`" List=`"{$script:lookupListId}`" ShowField=`"Title`" />"
            New-PnPMockField -InternalName 'Related' -Type 'LookupMulti' -SchemaXml "<Field Type=`"LookupMulti`" Name=`"Related`" Mult=`"TRUE`" List=`"{$script:lookupListId}`" ShowField=`"Title`" />"
            New-PnPMockField -InternalName 'Location' -Type 'TaxonomyFieldType' -SchemaXml (New-TaxonomyXml 'TaxonomyFieldType' 'Location')
            New-PnPMockField -InternalName 'Regions' -Type 'TaxonomyFieldTypeMulti' -SchemaXml (New-TaxonomyXml 'TaxonomyFieldTypeMulti' 'Regions')
            New-PnPMockField -InternalName 'Score' -Type 'Calculated' -ReadOnly
            New-PnPMockField -InternalName 'Modified' -Type 'DateTime' -ReadOnly
        )
    }

    function New-Utc([string] $Text) { [datetime]::SpecifyKind([datetime]::Parse($Text, [cultureinfo]::InvariantCulture), 'Utc') }

    function New-ExportItem([int] $Id, [hashtable] $Values) {
        $fieldValues = @{ ID = $Id; FSObjType = '0' }
        foreach ($key in $Values.Keys) { $fieldValues[$key] = $Values[$key] }
        [pscustomobject]@{ Id = $Id; FieldValues = $fieldValues }
    }

    function New-FullItem([int] $Id = 1) {
        New-ExportItem $Id @{
            Title    = 'Alpha'
            Budget   = [double] 1234.5
            Progress = [double] 0.25
            Seats    = 12
            Active   = $true
            Due      = New-Utc '2024-02-29T23:00:00'
            Start    = New-Utc '2024-03-01T08:30:00'
            Status   = 'Open'
            Colors   = [string[]] @('Red', 'Blue')
            Notes    = '<div><p>First</p><p>A &amp; B</p></div>'
            Plain    = "Line 1`nLine 2"
            Link     = [pscustomobject]@{ Url = 'https://contoso.example.com/a'; Description = 'Site A' }
            Owner    = [pscustomobject]@{ LookupId = 11; LookupValue = 'Adele Vance'; Email = 'adele.vance@contoso.example.com' }
            Team     = @(
                [pscustomobject]@{ LookupId = 12; LookupValue = 'Alex Wilber'; Email = '' }
                [pscustomobject]@{ LookupId = 30; LookupValue = 'PMO Members'; Email = '' }
            )
            Parent   = [pscustomobject]@{ LookupId = 1; LookupValue = 'Alpha' }
            Related  = @([pscustomobject]@{ LookupId = 1; LookupValue = 'Alpha' }, [pscustomobject]@{ LookupId = 2; LookupValue = 'Beta' })
            Location = [pscustomobject]@{ Label = 'Berlin'; TermGuid = '00000000-0000-0000-0000-0000000000e3'; WssId = 5 }
            Regions  = @(
                [pscustomobject]@{ Label = 'Germany'; TermGuid = '00000000-0000-0000-0000-0000000000e2'; WssId = 6 }
                [pscustomobject]@{ Label = 'France'; TermGuid = '00000000-0000-0000-0000-0000000000e4'; WssId = 7 }
            )
            Score    = 'float;#3'
            Modified = New-Utc '2024-06-01T10:00:00'
        }
    }

    function Register-ExportMock {
        param([object[]] $Field = (New-ExportField), [object[]] $Item = @(New-FullItem), [string[]] $Permission = @('ViewListItems'))
        Register-PnPMock -Field $Field -Permission $Permission -CurrentConnection (New-PnPMockConnection -Url $script:siteUrl)
        $script:Items = $Item
        $script:Views = @{
            'Open projects' = [pscustomobject]@{
                Title      = 'Open projects'
                ViewQuery  = "<Where><Eq><FieldRef Name='Status'/><Value Type='Choice'>Open</Value></Eq></Where><OrderBy><FieldRef Name='Title'/></OrderBy>"
                ViewFields = @('LinkTitle', 'Status', 'DocIcon')
            }
        }
        Mock -ModuleName SPListImport Get-PnPListItem {
            Add-PnPMockCall -Command 'Get-PnPListItem' -Parameter $PesterBoundParameters
            if ($Query) { return $script:Items | Where-Object { $_.FieldValues.Status -eq 'Open' } | Sort-Object { $_.FieldValues.Title } }
            $script:Items
        }
        Mock -ModuleName SPListImport Get-PnPView {
            Add-PnPMockCall -Command 'Get-PnPView' -Parameter $PesterBoundParameters
            $name = if ($Identity.Title) { $Identity.Title } else { "$Identity" }
            $script:Views[$name]
        }
        Mock -ModuleName SPListImport Get-PnPUser {
            Add-PnPMockCall -Command 'Get-PnPUser' -Parameter $PesterBoundParameters
            [pscustomobject]@{ Id = 11; Title = 'Adele Vance'; Email = 'adele.vance@contoso.example.com'; LoginName = 'i:0#.f|membership|adele.vance@contoso.example.com' }
            [pscustomobject]@{ Id = 12; Title = 'Alex Wilber'; Email = ''; LoginName = 'i:0#.f|membership|alex.wilber@contoso.example.com' }
        }
        Mock -ModuleName SPListImport Get-PnPGroup {
            Add-PnPMockCall -Command 'Get-PnPGroup' -Parameter $PesterBoundParameters
            [pscustomobject]@{ Id = 30; Title = 'PMO Members' }
        }
        Mock -ModuleName SPListImport Read-ImportTermSetTree {
            Add-PnPMockCall -Command 'Read-ImportTermSetTree' -Parameter $PesterBoundParameters
            [pscustomobject]@{ Found = $true; Terms = $script:TermTree }
        }
        # Write cmdlets: the export must never call them (list-export "read-only").
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'New-PnPBatch', 'Invoke-PnPBatch',
            'New-PnPUser', 'Remove-PnPUser', 'New-PnPGroup', 'Add-PnPGroupMember', 'New-PnPTerm', 'New-PnPTermSet',
            'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'Set-PnPList', 'Add-PnPView', 'Set-PnPView', 'Invoke-PnPSPRestMethod') {
            $body = [scriptblock]::Create("throw 'The export called the write cmdlet $command.'")
            Mock -ModuleName SPListImport $command $body
        }
    }

    function Invoke-Export {
        param([string] $File = 'export.json', [hashtable] $Extra = @{})
        $path = Join-Path $TestDrive $File
        $arguments = @{ SiteUrl = $script:siteUrl; List = 'Projects'; Path = $path }
        foreach ($key in $Extra.Keys) { $arguments[$key] = $Extra[$key] }
        Export-SPListData @arguments 6>$null 3>$null
    }

    # Reads the JSON file with System.Text.Json, as the importer does:
    # strings stay strings (ConvertFrom-Json would turn ISO dates into
    # DateTime values).
    function ConvertFrom-JsonElement([System.Text.Json.JsonElement] $Element) {
        switch ($Element.ValueKind) {
            'Object' {
                $object = [ordered]@{}
                foreach ($property in $Element.EnumerateObject()) { $object[$property.Name] = ConvertFrom-JsonElement $property.Value }
                [pscustomobject] $object
            }
            'Array' { , @(foreach ($item in $Element.EnumerateArray()) { ConvertFrom-JsonElement $item }) }
            'String' { $Element.GetString() }
            'Number' { $Element.GetDecimal() }
            'True' { $true }
            'False' { $false }
            default { $null }
        }
    }

    function Read-ExportJson([string] $File = 'export.json') {
        $document = [System.Text.Json.JsonDocument]::Parse([System.IO.File]::ReadAllText((Join-Path $TestDrive $File)))
        try { , @(foreach ($item in $document.RootElement.EnumerateArray()) { ConvertFrom-JsonElement $item }) } finally { $document.Dispose() }
    }
}

Describe 'Checks before connecting' {
    BeforeEach { Register-ExportMock }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'stops on an unknown extension, naming the supported formats' {
        { Invoke-Export -File 'projects.txt' } | Should -Throw -ErrorId 'SPListImport.ExportFormatUnknown*' -ExpectedMessage '*csv, xlsx, json*'
        Get-PnPMockCall | Should -BeNullOrEmpty
    }

    It 'takes the format from -Format over the extension' {
        $result = Invoke-Export -File 'projects.txt' -Extra @{ Format = 'csv' }
        $result.Format | Should -Be 'csv'
        (Get-Content -LiteralPath (Join-Path $TestDrive 'projects.txt') -TotalCount 1) | Should -Match 'Project name'
    }

    It 'stops when the file exists without -Force and leaves it unchanged' {
        $path = Join-Path $TestDrive 'projects.csv'
        Set-Content -LiteralPath $path -Value 'keep me'
        { Invoke-Export -File 'projects.csv' } | Should -Throw -ErrorId 'SPListImport.ExportFileExists*' -ExpectedMessage "*$path*"
        Get-Content -LiteralPath $path | Should -Be 'keep me'
        Get-PnPMockCall | Should -BeNullOrEmpty
    }

    It 'replaces an existing file with -Force' {
        $path = Join-Path $TestDrive 'projects.csv'
        Set-Content -LiteralPath $path -Value 'old'
        $null = Invoke-Export -File 'projects.csv' -Extra @{ Force = $true }
        (Get-Content -LiteralPath $path -TotalCount 1) | Should -Not -Be 'old'
    }

    It 'stops when the directory does not exist' {
        { Invoke-Export -File 'missing/projects.csv' } | Should -Throw -ErrorId 'SPListImport.ExportDirectoryNotFound*'
        Get-PnPMockCall | Should -BeNullOrEmpty
    }

    It 'stops for a site that is not SharePoint Online' {
        { Invoke-Export -Extra @{ SiteUrl = 'https://intranet.example.com/sites/pmo' } } | Should -Throw -ErrorId 'SPListImport.SiteNotSupported*'
        Get-PnPMockCall | Should -BeNullOrEmpty
    }
}

Describe 'Permission check' {
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'exports with view permission only' {
        Register-ExportMock -Permission @('ViewListItems')
        (Invoke-Export).ItemCount | Should -Be 1
    }

    It 'stops without view permission' {
        Register-ExportMock -Permission @('AddListItems')
        { Invoke-Export } | Should -Throw -ErrorId 'SPListImport.ListAccessDenied*'
        Get-PnPMockCall -Command 'Get-PnPListItem' | Should -BeNullOrEmpty
    }
}

Describe 'Exported fields and headers' {
    BeforeEach { Register-ExportMock }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'exports the writable and supported fields in schema order by default' {
        $result = Invoke-Export
        $result.Columns.InternalName | Should -Be @('Title', 'Budget', 'Progress', 'Seats', 'Active', 'Due', 'Start', 'Status', 'Colors',
            'Notes', 'Plain', 'Link', 'Owner', 'Team', 'Parent', 'Related', 'Location', 'Regions')
    }

    It 'exports exactly the named fields in the given order, read-only ones included' {
        $result = Invoke-Export -Extra @{ Fields = @('ID', 'project NAME', 'Modified') }
        $result.Columns.InternalName | Should -Be @('ID', 'Title', 'Modified')
        $row = (Read-ExportJson)[0]
        $row.PSObject.Properties.Name | Should -Be @('ID', 'Project name', 'Modified')
        $row.ID | Should -Be 1
        $row.Modified | Should -Be '2024-06-01T12:00:00'
    }

    It 'stops before reading items on an unknown field, naming it' {
        { Invoke-Export -Extra @{ Fields = @('Title', 'Colour') } } | Should -Throw -ErrorId 'SPListImport.ExportFieldNotFound*' -ExpectedMessage "*'Colour'*"
        Get-PnPMockCall -Command 'Get-PnPListItem' | Should -BeNullOrEmpty
    }

    It 'heads a column with the display name' {
        $result = Invoke-Export -Extra @{ Fields = @('Title') }
        $result.Columns[0].Header | Should -Be 'Project name'
    }

    It 'falls back to internal names for an ambiguous display name' {
        Register-ExportMock -Field @(
            New-PnPMockField -InternalName 'Code' -Type 'Text'
            New-PnPMockField -InternalName 'Code0' -Title 'Code' -Type 'Text'
            New-PnPMockField -InternalName 'Ref' -Title 'Status' -Type 'Text'
            New-PnPMockField -InternalName 'Status' -Title 'State' -Type 'Text'
        ) -Item @(New-ExportItem 1 @{ Code = 'a'; Code0 = 'b'; Ref = 'c'; Status = 'd' })
        $result = Invoke-Export
        $result.Columns.Header | Should -Be @('Code', 'Code0', 'Ref', 'State')
    }

    It 'writes a field type without a formatter as text with export-type-as-text once' {
        $result = Invoke-Export -Extra @{ Fields = @('Title', 'Score') }
        (Read-ExportJson)[0].Score | Should -Be 'float;#3'
        @($result.Warnings | Where-Object Code -EQ 'export-type-as-text').Count | Should -Be 1
    }
}

Describe 'Reading items' {
    BeforeEach {
        Register-ExportMock -Item @(
            New-ExportItem 1 @{ Title = 'Gamma'; Status = 'Open' }
            New-ExportItem 2 @{ Title = 'Beta'; Status = 'Done' }
            New-ExportItem 3 @{ Title = 'Folder'; Status = 'Open'; FSObjType = '1' }
            New-ExportItem 4 @{ Title = 'Alpha'; Status = 'Open' }
        )
    }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'reads all items in pages of 2000 with the exported fields, and skips folders' {
        $result = Invoke-Export
        $result.ItemCount | Should -Be 3
        $call = @(Get-PnPMockCall -Command 'Get-PnPListItem')
        $call.Count | Should -Be 1
        $call[0].Parameters.PageSize | Should -Be 2000
        $call[0].Parameters.Fields | Should -Contain 'FSObjType'
        $call[0].Parameters.Fields | Should -Contain 'Regions'
        (Read-ExportJson).'Project name' | Should -Be @('Gamma', 'Beta', 'Alpha')
    }

    It "exports a view's items and columns with its query" {
        $result = Invoke-Export -Extra @{ View = 'Open projects' }
        $result.View | Should -Be 'Open projects'
        $result.Columns.InternalName | Should -Be @('Title', 'Status')
        $query = (Get-PnPMockCall -Command 'Get-PnPListItem')[0].Parameters.Query
        $query | Should -BeLike "<View Scope='RecursiveAll'><Query><Where><Eq><FieldRef Name='Status'/>*</OrderBy></Query><ViewFields>*<FieldRef Name='Title'/><FieldRef Name='Status'/></ViewFields><RowLimit Paged='TRUE'>2000</RowLimit></View>"
        $query | Should -Not -BeLike '*DocIcon*'
        $rows = Read-ExportJson
        $rows.'Project name' | Should -Be @('Alpha', 'Gamma')
    }

    It 'keeps -Fields over the view columns' {
        $result = Invoke-Export -Extra @{ View = 'Open projects'; Fields = @('ID') }
        $result.Columns.InternalName | Should -Be @('ID')
        $result.ItemCount | Should -Be 2
    }

    It 'stops before reading items on an unknown view, naming it' {
        { Invoke-Export -Extra @{ View = 'Archive' } } | Should -Throw -ErrorId 'SPListImport.ExportViewNotFound*' -ExpectedMessage "*'Archive'*"
        Get-PnPMockCall -Command 'Get-PnPListItem' | Should -BeNullOrEmpty
    }
}

Describe 'Value forms' {
    BeforeEach { Register-ExportMock }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'writes every type in the importer''s form (JSON)' {
        $result = Invoke-Export
        $row = (Read-ExportJson)[0]
        $row.'Project name' | Should -Be 'Alpha'
        $row.Budget | Should -Be 1234.5
        $row.Progress | Should -Be 0.25
        $row.Seats | Should -Be 12
        $row.Active | Should -BeTrue
        $row.Due | Should -Be '2024-03-01'
        $row.Start | Should -Be '2024-03-01T09:30:00'
        $row.Status | Should -Be 'Open'
        $row.Colors | Should -Be @('Red', 'Blue')
        $row.Notes | Should -Be "First`nA & B"
        $row.Plain | Should -Be "Line 1`nLine 2"
        $row.Link | Should -Be 'https://contoso.example.com/a, Site A'
        $row.Owner | Should -Be 'adele.vance@contoso.example.com'
        $row.Team | Should -Be @('i:0#.f|membership|alex.wilber@contoso.example.com', 'PMO Members')
        $row.Parent | Should -Be 'Alpha'
        $row.Related | Should -Be @('Alpha', 'Beta')
        $row.Location | Should -Be 'Europe > Germany > Berlin'
        $row.Regions | Should -Be @('Europe > Germany', 'Europe > France')
        @($result.Warnings.Code) | Should -Be @('export-rich-text-flattened')
    }

    It 'writes a URL <Case>' -ForEach @(
        @{ Case = 'without a description as the address'; Value = @{ Url = 'https://contoso.example.com/b'; Description = '' }; Expected = 'https://contoso.example.com/b' }
        @{ Case = 'whose description is the address as the address'; Value = @{ Url = 'https://contoso.example.com/b'; Description = 'https://contoso.example.com/b' }; Expected = 'https://contoso.example.com/b' }
        @{ Case = 'with a description as address, description'; Value = @{ Url = 'https://contoso.example.com/b'; Description = 'B' }; Expected = 'https://contoso.example.com/b, B' }
    ) {
        Register-ExportMock -Item @(New-ExportItem 1 @{ Link = [pscustomobject] $Value })
        $null = Invoke-Export -Extra @{ Fields = @('Link') }
        (Read-ExportJson)[0].Link | Should -Be $Expected
    }

    It 'writes a Currency value culture-independently in CSV' {
        $null = Invoke-Export -File 'export.csv' -Extra @{ Fields = @('Budget', 'Progress') }
        $lines = Get-Content -LiteralPath (Join-Path $TestDrive 'export.csv')
        $lines[1] | Should -Be '1234.5,0.25'
    }

    It 'writes empty values as null' {
        Register-ExportMock -Item @(New-ExportItem 1 @{ Title = 'Alpha'; Budget = $null; Colors = [string[]] @(); Owner = $null })
        $null = Invoke-Export -Extra @{ Fields = @('Title', 'Budget', 'Colors', 'Owner', 'Due') }
        $row = (Read-ExportJson)[0]
        foreach ($name in 'Budget', 'Colors', 'Owner', 'Due') { $row.$name | Should -BeNullOrEmpty }
        $row.PSObject.Properties.Name | Should -Contain 'Due'
    }
}

Describe 'Dates' {
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'writes <Utc> UTC as <Expected> (<Case>)' -ForEach @(
        @{ Case = 'Berlin summer time'; Field = 'Start'; Utc = '2024-07-01T07:15:00'; Expected = '2024-07-01T09:15:00' }
        @{ Case = 'Berlin winter time'; Field = 'Start'; Utc = '2024-01-15T07:15:00'; Expected = '2024-01-15T08:15:00' }
        @{ Case = 'date only'; Field = 'Due'; Utc = '2024-06-30T22:00:00'; Expected = '2024-07-01' }
        @{ Case = 'first 02:30 of the fall change'; Field = 'Start'; Utc = '2024-10-27T00:30:00'; Expected = '2024-10-27T02:30:00+02:00' }
        @{ Case = 'second 02:30 of the fall change'; Field = 'Start'; Utc = '2024-10-27T01:30:00'; Expected = '2024-10-27T02:30:00+01:00' }
    ) {
        Register-ExportMock -Item @(New-ExportItem 1 @{ $Field = (New-Utc $Utc) })
        $null = Invoke-Export -Extra @{ Fields = @($Field) }
        (Read-ExportJson)[0].$Field | Should -Be $Expected
    }
}

Describe 'People, lookups and terms' {
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'reads site users and groups once for many items' {
        Register-ExportMock -Item @(1..5 | ForEach-Object { New-FullItem $_ })
        $result = Invoke-Export -Extra @{ Fields = @('Owner', 'Team') }
        $result.ItemCount | Should -Be 5
        @(Get-PnPMockCall -Command 'Get-PnPUser').Count | Should -Be 1
        @(Get-PnPMockCall -Command 'Get-PnPGroup').Count | Should -Be 1
    }

    It 'writes an unknown principal by display name with export-person-unresolved' {
        Register-ExportMock -Item @(New-ExportItem 7 @{ Owner = [pscustomobject]@{ LookupId = 99; LookupValue = 'Former Employee'; Email = '' } })
        $result = Invoke-Export -Extra @{ Fields = @('Owner') }
        (Read-ExportJson)[0].Owner | Should -Be 'Former Employee'
        $warning = @($result.Warnings)
        $warning.Code | Should -Be 'export-person-unresolved'
        $warning.Field | Should -Be 'Owner'
        $warning.ItemId | Should -Be 7
        $warning.Message | Should -Not -BeLike '*Former Employee*'
        $warning.Message | Should -BeLike '*ResolveUserDisplayNames*'
    }

    It 'reads the term set once and writes a removed term as its GUID with export-term-not-found' {
        Register-ExportMock -Item @(
            New-FullItem 1
            New-ExportItem 2 @{ Location = [pscustomobject]@{ Label = 'Gone'; TermGuid = '00000000-0000-0000-0000-0000000000ff'; WssId = 9 } }
        )
        $result = Invoke-Export -Extra @{ Fields = @('Location', 'Regions') }
        @(Get-PnPMockCall -Command 'Read-ImportTermSetTree').Count | Should -Be 1
        (Read-ExportJson)[1].Location | Should -Be '00000000-0000-0000-0000-0000000000ff'
        $warning = @($result.Warnings | Where-Object Code -EQ 'export-term-not-found')
        $warning.Count | Should -Be 1
        $warning[0].Field | Should -Be 'Location'
        $warning[0].ItemId | Should -Be 2
    }
}

Describe 'Rich text' {
    It 'flattens <Case>' -ForEach @(
        @{ Case = 'paragraphs and entities'; Html = '<p>First</p><p>A &amp; B</p>'; Expected = "First`nA & B" }
        @{ Case = 'line breaks'; Html = 'One<br>Two<br />Three'; Expected = "One`nTwo`nThree" }
        @{ Case = 'nested markup'; Html = '<div class="ExternalClass1"><p><strong>Bold</strong> and <a href="https://contoso.example.com">link</a></p></div>'; Expected = 'Bold and link' }
        @{ Case = 'blank lines and spaces'; Html = '<p>A</p><p>&nbsp;</p><p></p><p></p><p>B&#8203;</p>'; Expected = "A`n`nB" }
    ) {
        InModuleScope SPListImport -Parameters @{ Html = $Html } { ConvertTo-ExportPlainText $Html } | Should -Be $Expected
    }

    It 'warns once per field' {
        Register-ExportMock -Item @(1..3 | ForEach-Object { New-FullItem $_ })
        $result = Invoke-Export -Extra @{ Fields = @('Notes') }
        @($result.Warnings | Where-Object Code -EQ 'export-rich-text-flattened').Count | Should -Be 1
        $result.Warnings[0].ItemId | Should -BeNullOrEmpty
        Get-ChildItem $TestDrive -File | Remove-Item
    }
}

Describe 'File formats' {
    BeforeEach { Register-ExportMock -Item @(New-FullItem 1; New-ExportItem 2 @{ Title = '=1+2'; Colors = [string[]] @('Red;Dark') }) }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'writes CSV with BOM, a header row and joined multi-values' {
        $null = Invoke-Export -File 'export.csv' -Extra @{ Fields = @('Title', 'Colors', 'Active', 'Notes') }
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $TestDrive 'export.csv'))
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        $rows = Import-Csv -LiteralPath (Join-Path $TestDrive 'export.csv')
        $rows[0].'Project name' | Should -Be 'Alpha'
        $rows[0].Colors | Should -Be 'Red;Blue'
        $rows[0].Active | Should -Be 'true'
        $rows[0].Notes | Should -Be "First`nA & B"
        $rows[1].'Project name' | Should -Be '=1+2'
    }

    It 'warns when a multi-value item contains the delimiter, and accepts another delimiter' {
        $result = Invoke-Export -File 'export.csv' -Extra @{ Fields = @('Colors') }
        $warning = @($result.Warnings | Where-Object Code -EQ 'export-delimiter-in-value')
        $warning.Count | Should -Be 1
        $warning[0].ItemId | Should -Be 2
        Get-ChildItem $TestDrive -File | Remove-Item

        $result = Invoke-Export -File 'export.csv' -Extra @{ Fields = @('Colors'); MultiValueDelimiter = '|' }
        @($result.Warnings).Count | Should -Be 0
        (Import-Csv -LiteralPath (Join-Path $TestDrive 'export.csv'))[0].Colors | Should -Be 'Red|Blue'
    }

    It 'writes XLSX with typed cells, dates as text and no formulas' {
        $null = Invoke-Export -File 'export.xlsx' -Extra @{ Fields = @('Title', 'Budget', 'Seats', 'Active', 'Start', 'Colors') }
        $package = [OfficeOpenXml.ExcelPackage]::new([System.IO.FileInfo]::new((Join-Path $TestDrive 'export.xlsx')))
        try {
            $sheet = $package.Workbook.Worksheets['Items']
            $sheet | Should -Not -BeNullOrEmpty
            $sheet.Cells['A1'].Value | Should -Be 'Project name'
            $sheet.Cells['B2'].Value | Should -BeOfType [double]
            $sheet.Cells['B2'].Value | Should -Be 1234.5
            $sheet.Cells['C2'].Value | Should -Be 12
            $sheet.Cells['D2'].Value | Should -BeOfType [bool]
            $sheet.Cells['E2'].Value | Should -BeOfType [string]
            $sheet.Cells['E2'].Value | Should -Be '2024-03-01T09:30:00'
            $sheet.Cells['F2'].Value | Should -Be 'Red;Blue'
            $sheet.Cells['A3'].Value | Should -Be '=1+2'
            $sheet.Cells['A3'].Formula | Should -BeNullOrEmpty
        } finally { $package.Dispose() }
    }

    It 'writes JSON with numbers, booleans, arrays and null' {
        $null = Invoke-Export -Extra @{ Fields = @('Budget', 'Active', 'Due', 'Colors') }
        $text = Get-Content -LiteralPath (Join-Path $TestDrive 'export.json') -Raw
        $text | Should -Match '"Budget": 1234\.5'
        $text | Should -Match '"Active": true'
        $text | Should -Match '"Due": null'
        $rows = Read-ExportJson
        $rows[0].Colors | Should -Be @('Red', 'Blue')
        $rows[1].Colors | Should -Be @('Red;Dark')
        [System.IO.File]::ReadAllBytes((Join-Path $TestDrive 'export.json'))[0] | Should -Be ([byte][char]'[')
    }

    It 'writes no file when reading the items fails' {
        Mock -ModuleName SPListImport Get-PnPListItem { throw [System.Net.WebException]::new('The operation has timed out (page 2).') }
        { Invoke-Export -File 'export.csv' } | Should -Throw -ErrorId 'SPListImport.ExportReadFailed*'
        Get-ChildItem $TestDrive -File | Should -BeNullOrEmpty
    }

    It 'writes no file and leaves no temporary file when formatting fails' {
        Mock -ModuleName SPListImport Get-PnPUser { throw 'The site users could not be read.' }
        { Invoke-Export -File 'export.csv' -Extra @{ Fields = @('Team') } } | Should -Throw
        Get-ChildItem $TestDrive -File | Should -BeNullOrEmpty
    }
}

Describe 'Result and messages' {
    BeforeEach { Register-ExportMock -Item @(1..3 | ForEach-Object { New-FullItem $_ }) }
    AfterEach { Get-ChildItem $TestDrive -File | Remove-Item }

    It 'returns the export result' {
        $result = Invoke-Export -File 'export.xlsx'
        $result.PSObject.TypeNames[0] | Should -Be 'SPListImport.ExportResult'
        $result.Path | Should -Be (Join-Path $TestDrive 'export.xlsx')
        $result.Format | Should -Be 'xlsx'
        $result.SiteUrl | Should -Be $script:siteUrl
        $result.List | Should -Be 'Projects'
        $result.View | Should -BeNullOrEmpty
        $result.ItemCount | Should -Be 3
        $result.Columns[0].Header | Should -Be 'Project name'
        $result.Columns[0].InternalName | Should -Be 'Title'
        $result.Columns[0].Type | Should -Be 'Text'
    }

    It 'writes no value to the information, warning or verbose streams' {
        Register-ExportMock -Item @(New-FullItem 1; New-ExportItem 2 @{ Owner = [pscustomobject]@{ LookupId = 99; LookupValue = 'Former Employee'; Email = '' } })
        $path = Join-Path $TestDrive 'export.csv'
        $output = Export-SPListData -SiteUrl $script:siteUrl -List Projects -Path $path -Verbose 6>&1 3>&1 4>&1
        $messages = @($output | Where-Object { $_.PSObject.TypeNames[0] -ne 'SPListImport.ExportResult' } | ForEach-Object { "$_" })
        $messages | Should -Not -BeNullOrEmpty
        foreach ($value in 'Alpha', 'adele.vance', 'alex.wilber', 'Former Employee', 'Berlin', '1234.5', 'Site A', 'First') {
            $messages | Where-Object { $_ -like "*$value*" } | Should -BeNullOrEmpty -Because "'$value' is a value"
        }
        $messages | Where-Object { $_ -like 'Exported 2 item(s)*' } | Should -Not -BeNullOrEmpty
    }

    It 'calls no SharePoint write cmdlet' {
        $null = Invoke-Export
        Get-PnPMockCall | Where-Object Command -NotIn 'Get-PnPConnection', 'Get-PnPList', 'Get-PnPField', 'Get-PnPWeb', 'Get-PnPListItem',
        'Get-PnPUser', 'Get-PnPGroup', 'Read-ImportTermSetTree' | Should -BeNullOrEmpty
    }
}
