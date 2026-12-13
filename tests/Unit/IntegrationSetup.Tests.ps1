# Tests for tests/Integration/Initialize-TestList.ps1 (test tooling) with
# mocked PnP cmdlets: it builds the list that tests/Integration/README.md
# describes, only adds what is missing, and honors -WhatIf.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
    $script:setup = Join-Path $PSScriptRoot '../Integration/Initialize-TestList.ps1'
    $script:readme = Join-Path $PSScriptRoot '../Integration/README.md'
    $script:lookupId = [guid]'5b0c6c55-1111-4a4a-9c9c-000000000001'

    # In-memory site: lists by title, each with fields and items.
    function Clear-Site {
        $script:site = @{}
        $script:calls = [System.Collections.Generic.List[string]]::new()
    }

    function Add-SiteList([string] $Title, [guid] $Id = [guid]::NewGuid(), [string] $Template = '100') {
        $site[$Title] = @{
            List   = [pscustomobject]@{ Title = $Title; Id = $Id; BaseTemplate = $Template }
            Fields = [System.Collections.Generic.List[object]]::new()
            Items  = [System.Collections.Generic.List[hashtable]]::new()
        }
        foreach ($name in 'ID', 'Title', 'Created', 'Modified') {
            $site[$Title].Fields.Add([pscustomobject]@{ InternalName = $name; TypeAsString = 'Text' })
        }
    }

    function Register-SiteMock {
        Mock Get-PnPConnection { New-PnPMockConnection -Url 'https://contoso.sharepoint.com/sites/test' }
        Mock Get-PnPList { if ($site.ContainsKey("$Identity")) { $site["$Identity"].List } }
        Mock New-PnPList {
            $calls.Add("New-PnPList $Title")
            $id = if ($Title -eq 'SPListImport Lookup Target') { $lookupId } else { [guid]::NewGuid() }
            Add-SiteList $Title $id
            $site[$Title].List
        }
        Mock Get-PnPField { $site["$List"].Fields }
        Mock Add-PnPFieldFromXml {
            $xml = [xml] $FieldXml
            $calls.Add("Add-PnPFieldFromXml $($xml.Field.Name)")
            $site["$List"].Fields.Add([pscustomobject]@{ InternalName = $xml.Field.Name; TypeAsString = $xml.Field.Type; Xml = $FieldXml })
        }
        Mock Add-PnPTaxonomyField {
            $calls.Add("Add-PnPTaxonomyField $InternalName $TermSetPath $([bool] $MultiValue)")
            $type = if ($MultiValue) { 'TaxonomyFieldTypeMulti' } else { 'TaxonomyFieldType' }
            $site["$List"].Fields.Add([pscustomobject]@{ InternalName = $InternalName; TypeAsString = $type })
        }
        Mock Get-PnPListItem { $site["$List"].Items }
        Mock Add-PnPListItem {
            $calls.Add("Add-PnPListItem $List $($Values.Title)")
            $site["$List"].Items.Add($Values)
        }
    }

    function Invoke-Setup([hashtable] $Extra = @{}) {
        & $script:setup -TermSetPath 'SPListImport|Countries' @Extra 3>$null
    }
}

Describe 'Initialize-TestList.ps1' {
    BeforeEach {
        Clear-Site
        Register-SiteMock
    }

    It 'creates every field of the README table on an empty site' {
        $results = Invoke-Setup
        $readmeNames = [regex]::Matches((Get-Content $readme -Raw), '(?m)^\| `(It[A-Za-z]+)` \|') | ForEach-Object { $_.Groups[1].Value }
        $readmeNames.Count | Should -Be 17
        $created = @($results | Where-Object { $_.Object -eq 'Field' -and $_.Action -eq 'Created' } | ForEach-Object Name)
        ($created | Sort-Object) | Should -Be ($readmeNames | Sort-Object)

        @($results | Where-Object Object -EQ 'List' | ForEach-Object Action) | Should -Be @('Created', 'Created')
        $site['SPListImport Lookup Target'].Items.Title | Should -Be @('Alpha', 'Beta')
        $site['SPListImport Schema Test'].Items | Should -HaveCount 1
        $site['SPListImport Schema Test'].Items[0].ItCode | Should -Be 'IT-SEED-001'
    }

    It 'builds the field XML with the settings the integration tests check' {
        $null = Invoke-Setup
        $xml = @{}
        foreach ($field in $site['SPListImport Schema Test'].Fields | Where-Object { $_.PSObject.Properties['Xml'] }) {
            $xml[$field.InternalName] = ([xml] $field.Xml).Field
        }
        $xml.ItText.Required | Should -Be 'TRUE'
        $xml.ItText.MaxLength | Should -Be '120'
        $xml.ItNote.RichText | Should -Be 'FALSE'
        $xml.ItNumber.Min | Should -Be '0'
        $xml.ItNumber.Max | Should -Be '100'
        $xml.ItDate.Format | Should -Be 'DateOnly'
        @($xml.ItChoice.CHOICES.CHOICE) | Should -Be @('Open', 'Closed')
        $xml.ItChoice.FillInChoice | Should -Be 'FALSE'
        @($xml.ItMultiChoice.CHOICES.CHOICE) | Should -Be @('A', 'B', 'C')
        $xml.ItUser.UserSelectionMode | Should -Be 'PeopleOnly'
        $xml.ItUserMulti.UserSelectionMode | Should -Be 'PeopleAndGroups'
        $xml.ItUserMulti.Mult | Should -Be 'TRUE'
        $xml.ItLookup.List | Should -Be "{$lookupId}"
        $xml.ItLookup.ShowField | Should -Be 'Title'
        $xml.ItLookupMulti.List | Should -Be "{$lookupId}"
        $xml.ItLookupMulti.Mult | Should -Be 'TRUE'
        $xml.ItUrl.Format | Should -Be 'Hyperlink'
        $xml.ItCalculated.Formula | Should -Be '=ItNumber*2'
        $xml.ItCode.EnforceUniqueValues | Should -Be 'TRUE'
        $xml.ItCode.Indexed | Should -Be 'TRUE'
        $calls | Should -Contain 'Add-PnPTaxonomyField ItTaxonomy SPListImport|Countries False'
        $calls | Should -Contain 'Add-PnPTaxonomyField ItTaxonomyMulti SPListImport|Countries True'
    }

    It 'changes nothing on a second run' {
        $null = Invoke-Setup
        $calls.Clear()
        $results = Invoke-Setup
        $calls | Should -HaveCount 0
        @($results | Where-Object Action -NE 'Exists') | Should -HaveCount 0
    }

    It 'reports a field with another type as Mismatch and leaves it alone' {
        Add-SiteList 'SPListImport Schema Test'
        $site['SPListImport Schema Test'].Fields.Add([pscustomobject]@{ InternalName = 'ItNumber'; TypeAsString = 'Text' })
        $results = Invoke-Setup
        $mismatch = $results | Where-Object Name -EQ 'ItNumber'
        $mismatch.Action | Should -Be 'Mismatch'
        $mismatch.Detail | Should -Be 'is Text, expected Number'
        $calls | Should -Not -Contain 'Add-PnPFieldFromXml ItNumber'
    }

    It 'creates nothing with -WhatIf' {
        $results = Invoke-Setup @{ WhatIf = $true }
        $calls | Should -HaveCount 0
        $site.Count | Should -Be 0
        @($results | Where-Object Action -NE 'WhatIf') | Should -HaveCount 0
        @($results | Where-Object Object -EQ 'Field') | Should -HaveCount 17
    }

    It 'refuses a document library with the test list title' {
        Add-SiteList 'SPListImport Schema Test' -Template '101'
        { Invoke-Setup } | Should -Throw '*is not a custom list*'
        @($calls | Where-Object { $_ -like 'Add-PnPFieldFromXml*' }) | Should -HaveCount 0
    }

    It 'stops with a hint when not connected' {
        Mock Get-PnPConnection { throw 'not signed in' }
        { Invoke-Setup } | Should -Throw '*Connect-PnPOnline*'
        $calls | Should -HaveCount 0
    }
}
