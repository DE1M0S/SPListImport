# XML source adapter (xml-source; change add-xml-source-adapter).

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:xml = Join-Path $FixtureRoot 'xml'
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function Read-Fixture {
        param([string] $Name, [hashtable] $Options = @{})
        $path = Join-Path $xml $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } {
            @(Read-ImportSourceRecord -Path $P -Format (Resolve-ImportSourceFormat -Path $P) -Options $O)
        }
    }

    function Get-FixtureInfo {
        param([string] $Name, [hashtable] $Options = @{})
        $path = Join-Path $xml $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } {
            Get-ImportSourceInfo -Path $P -Format (Resolve-ImportSourceFormat -Path $P) -Options $O
        }
    }

    function Read-Text([string] $Text, [hashtable] $Options = @{}) {
        $path = Join-Path $TestDrive "$([guid]::NewGuid()).xml"
        [System.IO.File]::WriteAllText($path, $Text, [System.Text.UTF8Encoding]::new($false))
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } { @(Read-XmlSource -Path $P -Options $O) }
    }
}

Describe 'XML adapter' {
    Context 'fixtures (task 1.1)' {
        It '<Name> is well-formed: <WellFormed>' -ForEach @(
            @{ Name = 'flat.xml'; WellFormed = $true }
            @{ Name = 'wrapper.xml'; WellFormed = $true }
            @{ Name = 'attributes.xml'; WellFormed = $true }
            @{ Name = 'repeated.xml'; WellFormed = $true }
            @{ Name = 'nested.xml'; WellFormed = $true }
            @{ Name = 'nil.xml'; WellFormed = $true }
            @{ Name = 'namespaces.xml'; WellFormed = $true }
            @{ Name = 'namespace-clash.xml'; WellFormed = $true }
            @{ Name = 'locator.xml'; WellFormed = $true }
            @{ Name = 'tasks.xml'; WellFormed = $true }
            @{ Name = 'xxe.xml'; WellFormed = $true }
            @{ Name = 'billion-laughs.xml'; WellFormed = $true }
            @{ Name = 'malformed.xml'; WellFormed = $false }
        ) {
            # Well-formedness only: a parser that allows the DTD but never
            # resolves anything (no resolver, entity expansion capped).
            $settings = [System.Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = 'Parse'
            $settings.XmlResolver = $null
            $settings.MaxCharactersFromEntities = 1000
            $settings.ValidationType = 'None'
            $reader = [System.Xml.XmlReader]::Create((Join-Path $xml $Name), $settings)
            $ok = $true
            try {
                while ($reader.Read()) { }
            } catch [System.Xml.XmlException] {
                # Entity limits are not a well-formedness error.
                if ($_.Exception.Message -notmatch 'entit') { $ok = $false }
            } finally { $reader.Dispose() }
            $ok | Should -Be $WellFormed
        }
    }

    Context 'secure reader (task 1.2, design D1)' {
        It 'refuses a DTD with an external entity, without reading the entity' {
            $err = { Read-Fixture 'xxe.xml' } | Should -Throw -ErrorId 'SPListImport.DtdNotSupported' -PassThru
            $err.Exception.Message | Should -BeLike "*'xxe.xml' contains a document type definition*not supported*"
            $err.Exception.Message | Should -Not -BeLike '*root:*'
        }

        It 'refuses the entity-expansion (billion laughs) file' {
            { Read-Fixture 'billion-laughs.xml' } | Should -Throw -ErrorId 'SPListImport.DtdNotSupported'
        }

        It 'never opens a file named by an external entity' {
            $secret = Join-Path $TestDrive 'secret.txt'
            Set-Content -LiteralPath $secret -Value 'TOP-SECRET-VALUE'
            $uri = ([System.Uri] $secret).AbsoluteUri
            # Hold the secret file exclusively: any attempt to open it would fail differently.
            $lock = [System.IO.File]::Open($secret, 'Open', 'ReadWrite', 'None')
            try {
                $err = { Read-Text "<!DOCTYPE p [<!ENTITY s SYSTEM `"$uri`">]><p><r><t>&s;</t></r></p>" } |
                    Should -Throw -ErrorId 'SPListImport.DtdNotSupported' -PassThru
                $err.Exception.Message | Should -Not -BeLike '*TOP-SECRET*'
                "$($err.Exception.InnerException)" | Should -Not -BeLike '*being used by another process*'
            } finally { $lock.Dispose() }
        }

        It 'reports the line and position of a malformed file' {
            { Read-Fixture 'malformed.xml' } |
                Should -Throw -ErrorId 'SPListImport.SourceUnreadable' -ExpectedMessage "'malformed.xml' is not well-formed XML (line 5, position *): *'title' start tag on line 4*"
        }

        It 'reads the same file twice and leaves it unlocked' {
            (Read-Fixture 'flat.xml').Count | Should -Be 3
            (Read-Fixture 'flat.xml').Count | Should -Be 3
            [System.IO.File]::Open((Join-Path $xml 'flat.xml'), 'Open', 'ReadWrite', 'None').Dispose()
        }
    }

    Context 'record selection (task 2.1, D5)' {
        It 'reads the child elements of the root element by default' {
            $records = Read-Fixture 'flat.xml'
            $records.Count | Should -Be 3
            @($records.ForEach({ $_.Fields['title'] })) | Should -Be @('Alpha', 'Beta', 'Gamma')
        }

        It 'selects records with a slash-separated path from the root and ignores the rest' {
            $records = Read-Fixture 'wrapper.xml' @{ recordPath = 'export/projects/project' }
            $records.Count | Should -Be 2
            @($records[0].Fields.Keys) | Should -Be @('title')
        }

        It 'reads the wrapper children as the records without a path, skipping their nested content' {
            $info = Get-FixtureInfo 'wrapper.xml'
            $info.Details.records | Should -Be 2   # <meta> and <projects>
            @($info.FieldNames) | Should -Be @('generated')
            @($info.Details.skippedNested.Name) | Should -Be @('project')
        }

        It 'fails and names the path when it matches nothing' {
            { Read-Fixture 'wrapper.xml' @{ recordPath = 'export/items/item' } } |
                Should -Throw -ErrorId 'SPListImport.RecordPathInvalid' -ExpectedMessage "*'export/items/item' matches no element in 'wrapper.xml'*"
        }

        It 'names the root element when the path starts elsewhere' {
            { Read-Fixture 'wrapper.xml' @{ recordPath = 'projects/project' } } |
                Should -Throw -ErrorId 'SPListImport.RecordPathInvalid' -ExpectedMessage '*root element is <export>, not <projects>*'
        }

        It 'rejects a path that is not made of element names' {
            { Read-Fixture 'wrapper.xml' @{ recordPath = 'export//project[1]' } } | Should -Throw -ErrorId 'SPListImport.RecordPathInvalid' -ExpectedMessage '*not valid*'
        }
    }

    Context 'fields (task 2.2, D3, D4)' {
        It 'reads text-only child elements as strings' {
            $record = (Read-Fixture 'flat.xml')[0]
            $record.Fields['budget'] | Should -BeExactly '12.50'
            $record.Fields['budget'] | Should -BeOfType ([string])
            $record.Fields['due'] | Should -BeExactly '2024-03-01T00:00:00Z'
        }

        It 'reads attributes as @-fields, apart from elements of the same name' {
            $records = Read-Fixture 'attributes.xml'
            @($records[0].Fields.Keys) | Should -Be @('@id', '@status', 'title', 'id')
            $records[0].Fields['@id'] | Should -BeExactly 'P-7'
            $records[1].Fields['id'] | Should -BeExactly 'internal-8'
            $records[1].Fields['@status'] | Should -BeNullOrEmpty
        }

        It 'reads repeated elements as a list, without empty items; a single one stays a value' {
            $records = Read-Fixture 'repeated.xml'
            $records[0].Fields['tag'] | Should -Be @('Red', 'Blue')
            , $records[0].Fields['tag'] | Should -BeOfType ([object[]])
            $records[1].Fields['tag'] | Should -BeExactly 'Green'
            $records[2].Fields['tag'] | Should -Be @('Red')
        }

        It 'delivers null for xsi:nil and empty elements, ignores xsi and namespace attributes, keeps 007' {
            $record = (Read-Fixture 'nil.xml')[0]
            @($record.Fields.Keys) | Should -Be @('title', 'budget', 'note', 'code')
            $record.Fields['budget'] | Should -BeNullOrEmpty
            $record.Fields['note'] | Should -BeNullOrEmpty
            $record.Fields['code'] | Should -BeExactly '007'
            $record.Issues.Count | Should -Be 0
        }

        It 'uses local names for namespaced elements and attributes' {
            $record = (Read-Fixture 'namespaces.xml')[0]
            @($record.Fields.Keys) | Should -Be @('@id', 'title', 'status')
            $record.Fields['title'] | Should -BeExactly 'Alpha'
        }

        It 'fails on two elements with one local name in different namespaces' {
            { Read-Fixture 'namespace-clash.xml' } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage "*record 1, line 3*'title' in different namespaces*"
        }

        It 'fails on names that differ only in case across records' {
            { Read-Text '<p><r><Title>A</Title></r><r><title>B</title></r></p>' } | Should -Throw -ErrorId 'SPListImport.DuplicateFieldName'
        }

        It 'keeps CDATA and inner whitespace' {
            (Read-Text "<p><r><t><![CDATA[a < b]]></t><n>two  words</n></r></p>")[0].Fields['t'] | Should -BeExactly 'a < b'
            (Read-Text "<p><r><n>two  words</n></r></p>")[0].Fields['n'] | Should -BeExactly 'two  words'
        }
    }

    Context 'field set, nested content and locators (tasks 2.3, 2.4, D2)' {
        It 'unions the field names in order of first occurrence; a missing element is null' {
            $info = Get-FixtureInfo 'flat.xml'
            @($info.FieldNames) | Should -Be @('title', 'budget', 'due')
            $records = Read-Fixture 'flat.xml'
            $records[2].Fields.Contains('due') | Should -BeTrue
            $records[2].Fields['due'] | Should -BeNullOrEmpty
        }

        It 'skips nested elements and counts the records per element name' {
            $info = Get-FixtureInfo 'nested.xml'
            @($info.FieldNames) | Should -Be @('title', 'owner')
            @($info.Details.skippedNested.Name) | Should -Be @('owner', 'note')
            @($info.Details.skippedNested.Records) | Should -Be @(2, 1)
            @((Read-Fixture 'nested.xml')[0].Fields.Keys) | Should -Not -Contain 'mail'
        }

        It 'marks a record whose element is nested where other records have text' {
            $records = Read-Fixture 'nested.xml'
            @($records[0].Issues.Code) | Should -Be @('read-value-nested')
            $records[0].Issues[0].Field | Should -Be 'owner'
            @($records[1].Issues.Code) | Should -Be @('read-value-nested')
            $records[2].Issues.Count | Should -Be 0
            $records[2].Fields['owner'] | Should -BeExactly 'unknown'
        }

        It 'locates the fifth record by index and the line of its start tag' {
            $records = Read-Fixture 'locator.xml'
            $records.Count | Should -Be 5
            $records[4].Locator.Source | Should -Be 'locator.xml'
            $records[4].Locator.Display | Should -Be 'locator.xml, record 5, line 88'
            $records[4].Locator.Parts['record'] | Should -Be 5
            $records[4].Locator.Parts['line'] | Should -Be 88
        }

        It 'reads a root element without children as no records' {
            (Read-Text '<projects/>').Count | Should -Be 0
        }
    }

    Context 'registration (task 3.1)' {
        It 'derives xml from <_>' -ForEach 'projects.xml', 'EXPORT.XML' {
            InModuleScope SPListImport -Parameters @{ File = $_ } { Resolve-ImportSourceFormat -Path $File } | Should -Be 'xml'
        }

        It 'lists xml among the supported formats' {
            InModuleScope SPListImport { Get-ImportSourceFormat } | Should -Contain 'xml'
        }
    }
}

Describe 'XML source in an import' {
    BeforeEach {
        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Tags' -Type 'MultiChoice' -SchemaXml '<Field Type="MultiChoice" Name="Tags" DisplayName="Tags"><CHOICES><CHOICE>Red</CHOICE><CHOICE>Blue</CHOICE><CHOICE>Green</CHOICE></CHOICES></Field>'
            New-PnPMockField -InternalName 'Budget' -Type 'Currency'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
    }

    It 'converts XML repeated elements exactly like CSV "Red;Blue" and JSON ["Red","Blue"] (task 3.2)' {
        $written = foreach ($file in (Join-Path $xml 'tasks.xml'), (Join-Path $FixtureRoot 'json/tasks.json'), (Join-Path $FixtureRoot 'json/tasks.csv')) {
            Clear-PnPMockCall
            $result = Import-SPListData -Path $file -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports `
                -Execute -Confirm:$false -BatchSize 1 6>$null
            $result.Created | Should -Be 2
            , @(Get-PnPMockCall -Command 'Add-PnPListItem' | ForEach-Object { $_.Parameters['Values'] | ConvertTo-Json -Compress })
        }
        $fromXml, $fromJson, $fromCsv = $written
        $fromXml | Should -Be $fromCsv
        $fromJson | Should -Be $fromCsv
        $fromXml[0] | Should -BeLike '*"Tags":`["Red","Blue"`]*'
    }

    It 'warns about skipped nested elements and shows XML locators in the report' {
        $source = Join-Path $TestDrive 'owners.xml'
        Set-Content -LiteralPath $source -Encoding utf8NoBOM -Value @'
<projects>
  <project><Title>A</Title><owner><mail>a@contoso.example.com</mail></owner></project>
  <project><Title>B</Title></project>
</projects>
'@
        $warnings = $null
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -WarningVariable warnings 3>$null 6>$null
        @($warnings | Where-Object { "$_" -like "source-nested-skipped: 'owner' was skipped in 1 record(s)*" }).Count | Should -Be 1
        $report = Get-Content -Raw -LiteralPath $result.ReportPath | ConvertFrom-Json
        $report.source.format | Should -Be 'xml'
        $report.source.skippedNested[0].name | Should -Be 'owner'
        $report.records[1].locator.display | Should -Be 'owners.xml, record 2, line 3'
        Test-Json -Json (Get-Content -Raw $result.ReportPath) -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
    }

    It 'takes the record path from the command line' {
        $result = Import-SPListData -Path (Join-Path $xml 'wrapper.xml') -RecordPath 'export/projects/project' -SiteUrl $siteUrl -List 'Projects' `
            -ReportDirectory $reports -Mapping @{ title = 'Title' } 6>$null
        $result.Valid | Should -Be 2
    }
}
