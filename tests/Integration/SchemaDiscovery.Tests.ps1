# Opt-in integration test against a real SharePoint Online test list.
# Configuration and the required test list: tests/Integration/README.md.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }

    function Get-SchemaSnapshot($Connection) {
        $list = Get-PnPList -Identity $script:listName -Connection $Connection -Includes ContentTypes
        [pscustomobject]@{
            Fields       = @(Get-PnPField -List $list -Connection $Connection |
                    Sort-Object InternalName | ForEach-Object { "$($_.InternalName)|$($_.SchemaXml)" })
            ContentTypes = @($list.ContentTypes | ForEach-Object { "$($_.StringId)|$($_.Name)" } | Sort-Object)
        }
    }
}

Describe 'Schema discovery against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $bound = @{ SiteUrl = $siteUrl; List = $listName; ClientId = $env:SPLISTIMPORT_IT_CLIENTID }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $bound.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $bound.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }
        $script:context = & (Get-Module SPListImport) {
            param($Bound)
            $options = Get-ImportOption -BoundParameters $Bound
            $context = @{ Options = $options; Connection = $null; AuthenticationMethod = $null; Schema = $null }
            $context.Connection = Connect-ImportTarget -Context $context
            $context
        } $bound

        $script:before = Get-SchemaSnapshot $context.Connection
        & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 6>$null
        $script:after = Get-SchemaSnapshot $context.Connection
        $script:byName = @{}
        foreach ($field in $context.Schema.Fields) { $byName[$field.InternalName] = $field }
    }

    It 'leaves the list schema unchanged (fields, field XML, content types)' {
        $after.Fields | Should -Be $before.Fields
        $after.ContentTypes | Should -Be $before.ContentTypes
    }

    It 'reads the site time zone' {
        $context.Schema.TimeZone.WindowsId | Should -Not -BeNullOrEmpty
        $context.Schema.TimeZone.TimeZoneInfo | Should -BeOfType ([TimeZoneInfo])
    }

    It 'describes <Name> as <Type>' -ForEach @(
        @{ Name = 'ItText'; Type = 'Text'; Check = { $_.Required | Should -BeTrue; $_.MaxLength | Should -Be 120 } }
        @{ Name = 'ItNote'; Type = 'Note'; Check = { $_.RichText | Should -BeFalse } }
        @{ Name = 'ItNumber'; Type = 'Number'; Check = { $_.MinimumValue | Should -Be 0; $_.MaximumValue | Should -Be 100 } }
        @{ Name = 'ItCurrency'; Type = 'Currency'; Check = {} }
        @{ Name = 'ItBoolean'; Type = 'Boolean'; Check = {} }
        @{ Name = 'ItDate'; Type = 'DateTime'; Check = { $_.DateOnly | Should -BeTrue } }
        @{ Name = 'ItChoice'; Type = 'Choice'; Check = { $_.Choices | Should -Be @('Open', 'Closed'); $_.FillInChoice | Should -BeFalse } }
        @{ Name = 'ItMultiChoice'; Type = 'MultiChoice'; Check = { $_.AllowMultipleValues | Should -BeTrue } }
        @{ Name = 'ItUser'; Type = 'User'; Check = { $_.UserSelectionMode | Should -Be 'PeopleOnly' } }
        @{ Name = 'ItUserMulti'; Type = 'UserMulti'; Check = { $_.AllowMultipleValues | Should -BeTrue; $_.UserSelectionMode | Should -Be 'PeopleAndGroups' } }
        @{ Name = 'ItLookup'; Type = 'Lookup'; Check = { $_.LookupList | Should -Not -BeNullOrEmpty; $_.LookupField | Should -Be 'Title' } }
        @{ Name = 'ItLookupMulti'; Type = 'LookupMulti'; Check = { $_.AllowMultipleValues | Should -BeTrue } }
        @{ Name = 'ItUrl'; Type = 'URL'; Check = {} }
        @{ Name = 'ItTaxonomy'; Type = 'TaxonomyFieldType'; Check = { $_.TermSetId | Should -Not -BeNullOrEmpty } }
        @{ Name = 'ItTaxonomyMulti'; Type = 'TaxonomyFieldTypeMulti'; Check = { $_.AllowMultipleValues | Should -BeTrue } }
    ) {
        $descriptor = $byName[$Name]
        $descriptor | Should -Not -BeNullOrEmpty
        $descriptor.Type | Should -Be $Type
        $descriptor.Writable | Should -BeTrue
        $descriptor | ForEach-Object $Check
    }

    It 'excludes the calculated field and the system fields' {
        $byName['ItCalculated'].Writable | Should -BeFalse
        $byName['ItCalculated'].ExclusionReason | Should -Be 'computed-type'
        foreach ($name in 'ID', 'Created', 'Modified', 'Author', 'Editor', 'ContentType') {
            $byName[$name].Writable | Should -BeFalse -Because $name
        }
    }
}
