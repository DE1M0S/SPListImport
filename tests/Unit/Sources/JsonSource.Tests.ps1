# JSON source adapter (json-source; change add-json-source-adapter).

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:json = Join-Path $FixtureRoot 'json'
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function Read-Fixture {
        param([string] $Name, [hashtable] $Options = @{})
        $path = Join-Path $json $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } {
            @(Read-ImportSourceRecord -Path $P -Format (Resolve-ImportSourceFormat -Path $P) -Options $O)
        }
    }

    function Get-FixtureInfo {
        param([string] $Name, [hashtable] $Options = @{})
        $path = Join-Path $json $Name
        InModuleScope SPListImport -Parameters @{ P = $path; O = $Options } {
            Get-ImportSourceInfo -Path $P -Format (Resolve-ImportSourceFormat -Path $P) -Options $O
        }
    }

    function Write-TempJson([string] $Text, [string] $Name = "$([guid]::NewGuid()).json") {
        $path = Join-Path $TestDrive $Name
        [System.IO.File]::WriteAllText($path, $Text, [System.Text.UTF8Encoding]::new($false))
        $path
    }

    function Read-Path([string] $Path, [hashtable] $Options = @{}) {
        InModuleScope SPListImport -Parameters @{ P = $Path; O = $Options } { @(Read-JsonSource -Path $P -Options $O) }
    }
}

Describe 'JSON adapter' {
    Context 'fixtures (task 1.1)' {
        It '<Name> is valid JSON: <Valid>' -ForEach @(
            @{ Name = 'top-level-array.json'; Valid = $true }
            @{ Name = 'wrapper.json'; Valid = $true }
            @{ Name = 'root-object.json'; Valid = $true }
            @{ Name = 'scalars.json'; Valid = $true }
            @{ Name = 'number-out-of-range.json'; Valid = $true }
            @{ Name = 'lists.json'; Valid = $true }
            @{ Name = 'nested.json'; Valid = $true }
            @{ Name = 'not-object.json'; Valid = $true }
            @{ Name = 'duplicate-key.json'; Valid = $true }
            @{ Name = 'optional-property.json'; Valid = $true }
            @{ Name = 'tasks.json'; Valid = $true }
            @{ Name = 'paths.json'; Valid = $true }
            @{ Name = 'skipped.json'; Valid = $true }
            @{ Name = 'path-collision.json'; Valid = $true }
            @{ Name = 'trailing-comma.json'; Valid = $false }
        ) {
            Test-Json -Json (Get-Content -Raw -LiteralPath (Join-Path $json $Name)) -ErrorAction SilentlyContinue | Should -Be $Valid
        }
    }

    Context 'document loading (task 1.2, design D1)' {
        It 'rejects a trailing comma and reports where the problem is' {
            { Read-Fixture 'trailing-comma.json' } |
                Should -Throw -ErrorId 'SPListImport.SourceUnreadable' -ExpectedMessage "'trailing-comma.json' is not valid JSON (line 1, position *): *trailing comma*"
        }

        It 'rejects comments' {
            $path = Write-TempJson "[ { `"title`": `"Alpha`" } // note`n]"
            { Read-Path $path } | Should -Throw -ErrorId 'SPListImport.SourceUnreadable' -ExpectedMessage '*not valid JSON (line 1, position *'
        }

        It 'rejects a file that is not UTF-8' {
            $path = Join-Path $TestDrive 'latin1.json'
            [System.IO.File]::WriteAllBytes($path, [System.Text.Encoding]::Latin1.GetBytes("[ { `"title`": `"Gr$([char]0x00FC)n`" } ]"))
            { Read-Path $path } | Should -Throw -ErrorId 'SPListImport.SourceEncodingInvalid' -ExpectedMessage '*must be UTF-8*'
        }

        It 'accepts a UTF-8 byte-order mark' {
            $path = Join-Path $TestDrive 'bom.json'
            [System.IO.File]::WriteAllText($path, "[ { `"title`": `"Gr$([char]0x00FC)n`" } ]", [System.Text.UTF8Encoding]::new($true))
            (Read-Path $path)[0].Fields['title'] | Should -BeExactly "Gr$([char]0x00FC)n"
        }

        It 'reads the same file twice in one session (the document is disposed)' {
            (Read-Fixture 'top-level-array.json').Count | Should -Be 2
            (Read-Fixture 'top-level-array.json').Count | Should -Be 2
            $path = Join-Path $json 'top-level-array.json'
            # Not locked: the file can be opened for writing afterwards.
            $stream = [System.IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
            $stream.Dispose()
        }
    }

    Context 'record selection (task 2.1, D3)' {
        It 'reads the elements of a top-level array as records' {
            $records = Read-Fixture 'top-level-array.json'
            $records.Count | Should -Be 2
            $records[0].Fields['title'] | Should -BeExactly 'Alpha'
            $records[1].Fields['title'] | Should -BeExactly 'Beta'
        }

        It 'selects a nested array with a dot-separated record path and ignores the rest' {
            $records = Read-Fixture 'wrapper.json' @{ recordPath = 'export.projects' }
            $records.Count | Should -Be 5
            @($records[0].Fields.Keys) | Should -Be @('title', 'status')
        }

        It 'fails on a root object without a record path and suggests the option' {
            { Read-Fixture 'root-object.json' } |
                Should -Throw -ErrorId 'SPListImport.RecordPathRequired' -ExpectedMessage '*root value*is an object, not an array of records*-RecordPath*'
        }

        It 'fails and names the path when it leads to <Case>' -ForEach @(
            @{ Case = 'an object'; Path = 'export'; Message = "*'export' does not lead to an array*'`$.export' is an object." }
            @{ Case = 'a missing property'; Path = 'export.items'; Message = "*'export.items'*has no property 'items'*" }
            @{ Case = 'a property below a non-object'; Path = 'export.projects.title'; Message = "*'export.projects.title'*'`$.export.projects' is an array, not an object*" }
            @{ Case = 'a differently cased property'; Path = 'Export.projects'; Message = '*case-sensitive*' }
        ) {
            { Read-Fixture 'wrapper.json' @{ recordPath = $Path } } | Should -Throw -ErrorId 'SPListImport.RecordPathInvalid' -ExpectedMessage $Message
        }

        It 'rejects an empty path segment' {
            { Read-Fixture 'wrapper.json' @{ recordPath = 'export..projects' } } | Should -Throw -ErrorId 'SPListImport.RecordPathInvalid' -ExpectedMessage '*not valid*'
        }
    }

    Context 'values (task 2.2)' {
        BeforeAll { $script:record = (Read-Fixture 'scalars.json')[0] }

        It 'keeps a date-like string as a string' {
            $record.Fields['due'] | Should -BeExactly '2024-03-01T00:00:00Z'
            $record.Fields['due'] | Should -BeOfType ([string])
        }

        It 'keeps the exact digits of a number, including the scale of 12.50' {
            $record.Fields['budget'] | Should -BeOfType ([decimal])
            $record.Fields['budget'].ToString([cultureinfo]::InvariantCulture) | Should -BeExactly '12.50'
            $record.Fields['count'] | Should -Be ([decimal] 3)
            $record.Fields['ratio'] | Should -Be ([decimal] 150)
        }

        It 'maps booleans, null and numeric-looking strings' {
            $record.Fields['active'] | Should -BeExactly $true
            $record.Fields['archived'] | Should -BeExactly $false
            $record.Fields.Contains('note') | Should -BeTrue
            $record.Fields['note'] | Should -BeNullOrEmpty
            $record.Fields['code'] | Should -BeExactly '007'
            $record.Issues.Count | Should -Be 0
        }

        It 'gives a number outside the decimal range a read issue' {
            $record = (Read-Fixture 'number-out-of-range.json')[0]
            @($record.Issues.Code) | Should -Be @('read-number-out-of-range')
            $record.Issues[0].Field | Should -Be 'budget'
            $record.Fields['budget'] | Should -BeNullOrEmpty
        }

        It 'turns arrays of scalars into lists without nulls, and an empty array into null' {
            $records = Read-Fixture 'lists.json'
            $records[0].Fields['tags'] | Should -Be @('Red', 'Blue')
            , $records[0].Fields['tags'] | Should -BeOfType ([object[]])
            $records[0].Fields['scores'] | Should -Be @([decimal] 1, [decimal] 2.50)
            $records[0].Fields['flags'] | Should -Be @($true, $false)
            $records[1].Fields.Contains('tags') | Should -BeTrue
            $records[1].Fields['tags'] | Should -BeNullOrEmpty
        }

        It 'gives a list with an out-of-range number a read issue' {
            $record = (Read-Path (Write-TempJson '[ { "title": "A", "scores": [1, 1e40] } ]'))[0]
            @($record.Issues.Code) | Should -Be @('read-number-out-of-range')
            $record.Issues[0].Field | Should -Be 'scores'
        }
    }

    Context 'record shape (task 2.3, D2)' {
        It 'gives a non-object element a read issue and keeps reading' {
            $records = Read-Fixture 'not-object.json'
            $records.Count | Should -Be 4
            $records[0].Issues.Count | Should -Be 0
            foreach ($n in 1..3) {
                @($records[$n].Issues.Code) | Should -Be @('read-record-not-object')
                $records[$n].Fields['title'] | Should -BeNullOrEmpty
            }
            $records[1].Issues[0].Message | Should -BeExactly 'An object was expected for the record, but the element is a number.'
            $records[3].Issues[0].Message | Should -BeLike '*is an array.'
        }

        It 'gives a duplicate property a read issue naming it' {
            $record = (Read-Fixture 'duplicate-key.json')[0]
            @($record.Issues.Code) | Should -Be @('read-duplicate-property')
            $record.Issues[0].Field | Should -Be 'title'
            $record.Issues[0].Message | Should -BeLike "*'title' more than once*"
        }

        It 'reads nested objects as path fields and skips arrays of objects' {
            $info = Get-FixtureInfo 'nested.json'
            @($info.FieldNames) | Should -Be @('title', 'owner.mail', 'owner')
            $skipped = @($info.Details.skippedNested)
            @($skipped.Name) | Should -Be @('history')
            @($skipped.Records) | Should -Be @(1)
            $records = Read-Fixture 'nested.json'
            $records[0].Fields['owner.mail'] | Should -BeExactly 'adele@contoso.example.com'
            $records[0].Fields['owner'] | Should -BeNullOrEmpty
            ($records | ForEach-Object { $_.Issues.Count } | Measure-Object -Sum).Sum | Should -Be 0
        }
    }

    Context 'field paths (change add-nested-field-paths, tasks 1.2, 2.1, 2.2)' {
        It 'flattens objects at any depth into path fields in document order' {
            $info = Get-FixtureInfo 'paths.json'
            @($info.FieldNames) | Should -Be @('title', 'owner.mail', 'owner.address.city', 'owner.tags')
            $record = (Read-Fixture 'paths.json')[0]
            $record.Fields['owner.mail'] | Should -BeExactly 'adele@contoso.example.com'
            $record.Fields['owner.address.city'] | Should -BeExactly 'Seattle'
            $record.Fields['owner.tags'] | Should -Be @('Red', 'Blue')
            , $record.Fields['owner.tags'] | Should -BeOfType ([object[]])
            $record.Fields.Contains('owner') | Should -BeFalse
            $record.Issues.Count | Should -Be 0
        }

        It 'delivers no field for an empty object' {
            @((Get-FixtureInfo 'paths.json').FieldNames) | Should -Not -Contain 'extra'
            @((Get-FixtureInfo 'paths.json').Details.skippedNested).Count | Should -Be 0
        }

        It 'reports a duplicate key in a nested object with its full path' {
            $record = (Read-Fixture 'paths.json')[1]
            @($record.Issues.Code) | Should -Be @('read-duplicate-property')
            $record.Issues[0].Field | Should -Be 'owner.mail'
            $record.Issues[0].Message | Should -BeLike "*'owner.mail' more than once*"
            $record.Fields['owner.mail'] | Should -BeExactly 'lee@contoso.example.com'
        }

        It 'skips an array of objects at a deeper level and counts the records per path' {
            $info = Get-FixtureInfo 'skipped.json'
            @($info.FieldNames) | Should -Be @('title', 'history', 'owner.mail', 'owner')
            @($info.Details.skippedNested.Name) | Should -Be @('owner.roles', 'history')
            @($info.Details.skippedNested.Records) | Should -Be @(1, 1)
            (Read-Fixture 'skipped.json')[0].Fields['owner.mail'] | Should -BeExactly 'adele@contoso.example.com'
        }

        It 'marks a record that skips content where other records deliver the field' {
            $records = Read-Fixture 'skipped.json'
            $records[0].Fields['history'] | Should -BeExactly 'none'
            $records[0].Issues.Count | Should -Be 0   # owner.roles is no field anywhere
            @($records[1].Issues.Code) | Should -Be @('read-value-nested')
            $records[1].Issues[0].Field | Should -Be 'history'
            $records[1].Issues[0].Message | Should -BeLike "*'history' holds an array of objects or arrays*"
        }

        It 'marks a record that skips content where other records deliver a field below it' {
            $records = Read-Path (Write-TempJson '[ { "history": { "at": "2026-01-01" } }, { "history": [ { "at": "2026-02-01" } ] } ]')
            $records[0].Fields['history.at'] | Should -BeExactly '2026-01-01'
            @($records[1].Issues.Code) | Should -Be @('read-value-nested')
            $records[1].Issues[0].Field | Should -Be 'history'
        }

        It 'reads an object in one record and null in another without an issue' {
            $records = Read-Fixture 'skipped.json'
            $records[1].Fields.Contains('owner') | Should -BeTrue
            $records[1].Fields['owner'] | Should -BeNullOrEmpty
            $records[1].Fields['owner.mail'] | Should -BeNullOrEmpty
            $records[0].Fields['owner'] | Should -BeNullOrEmpty
            @($records[1].Issues | Where-Object Field -Like 'owner*').Count | Should -Be 0
        }

        It 'fails when a literal name with a dot and a path form the same field name' {
            { Read-Fixture 'path-collision.json' } | Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' `
                -ExpectedMessage "*'path-collision.json'*the name 'owner.mail' and from the path 'owner' > 'mail'*"
        }

        It 'fails on the same collision within one record' {
            { Read-Path (Write-TempJson '[ { "owner": { "mail": "a@contoso.example.com" }, "owner.mail": "b@contoso.example.com" } ]') } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage "*the path 'owner' > 'mail' and from the name 'owner.mail'*"
        }

        It 'fails on a path that differs only in case from another field name' {
            { Read-Path (Write-TempJson '[ { "Owner.Mail": "a" }, { "owner": { "mail": "b" } } ]') } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage '*compared case-insensitively*'
        }

        It 'fails on names that differ only in case across records' {
            { Read-Path (Write-TempJson '[ { "Title": "A" }, { "title": "B" } ]' 'case.json') } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage "*'case.json'*"
        }

        It 'trims property names' {
            (Read-Path (Write-TempJson '[ { " title ": "A" } ]'))[0].Fields.Keys | Should -Be @('title')
        }

        It 'gives a property with an empty name a read issue' {
            @((Read-Path (Write-TempJson '[ { "": "A", "title": "B" } ]'))[0].Issues.Code) | Should -Be @('read-property-name-empty')
        }
    }

    Context 'field set and locators (task 2.4, D4, D5)' {
        It 'unions the property names in order of first occurrence; a missing property is null' {
            $info = Get-FixtureInfo 'optional-property.json'
            @($info.FieldNames) | Should -Be @('title', 'due')
            $records = Read-Fixture 'optional-property.json'
            $records[0].Fields.Contains('due') | Should -BeTrue
            $records[0].Fields['due'] | Should -BeNullOrEmpty
            $records[1].Fields['due'] | Should -BeExactly '2026-05-01'
        }

        It 'locates records by file and JSON path with a 0-based index' {
            $records = Read-Fixture 'wrapper.json' @{ recordPath = 'export.projects' }
            $records[4].Locator.Source | Should -Be 'wrapper.json'
            $records[4].Locator.Display | Should -Be 'wrapper.json, $.export.projects[4]'
            $records[4].Locator.Parts['path'] | Should -Be '$.export.projects[4]'
            $records[4].Locator.Parts['index'] | Should -Be 4
            (Read-Fixture 'top-level-array.json')[1].Locator.Display | Should -Be 'top-level-array.json, $[1]'
        }

        It 'reports the record path and record count in the source info' {
            $info = Get-FixtureInfo 'wrapper.json' @{ recordPath = 'export.projects' }
            $info.Details.recordPath | Should -Be '$.export.projects'
            $info.Details.records | Should -Be 5
        }

        It 'reads an empty record array as no records' {
            $path = Write-TempJson '[]'
            (Read-Path $path).Count | Should -Be 0
            @((InModuleScope SPListImport -Parameters @{ P = $path } { Get-JsonSourceInfo -Path $P }).FieldNames).Count | Should -Be 0
        }
    }

    Context 'registration (task 3.1)' {
        It 'derives json from <_>' -ForEach 'projects.json', 'EXPORT.JSON' {
            InModuleScope SPListImport -Parameters @{ File = $_ } { Resolve-ImportSourceFormat -Path $File } | Should -Be 'json'
        }

        It 'lists json among the supported formats' {
            InModuleScope SPListImport { Get-ImportSourceFormat } | Should -Contain 'json'
        }
    }
}

Describe 'JSON source in an import' {
    BeforeEach {
        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Tags' -Type 'MultiChoice' -SchemaXml '<Field Type="MultiChoice" Name="Tags" DisplayName="Tags"><CHOICES><CHOICE>Red</CHOICE><CHOICE>Blue</CHOICE><CHOICE>Green</CHOICE></CHOICES></Field>'
            New-PnPMockField -InternalName 'Budget' -Type 'Currency'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
    }

    It 'converts a JSON record with list values exactly like the equivalent CSV record (task 3.2)' {
        $written = foreach ($file in 'tasks.json', 'tasks.csv') {
            Clear-PnPMockCall
            $result = Import-SPListData -Path (Join-Path $json $file) -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports `
                -Execute -Confirm:$false -BatchSize 1 6>$null
            $result.Created | Should -Be 2
            , @(Get-PnPMockCall -Command 'Add-PnPListItem' | ForEach-Object { $_.Parameters['Values'] })
        }
        $fromJson, $fromCsv = $written
        $fromJson.Count | Should -Be 2
        for ($i = 0; $i -lt 2; $i++) {
            ($fromJson[$i] | ConvertTo-Json -Compress) | Should -Be ($fromCsv[$i] | ConvertTo-Json -Compress)
        }
        $fromJson[0]['Tags'] | Should -Be @('Red', 'Blue')
        $fromJson[0]['Budget'] | Should -Be 1200.50
    }

    It 'warns about skipped nested content and reports it' {
        $source = Join-Path $TestDrive 'owners.json'
        Set-Content -LiteralPath $source -Encoding utf8NoBOM -Value (
            '[ { "Title": "A", "history": [ { "at": "2026-01-01" } ] }, { "Title": "B", "history": [ { "at": "2026-02-01" } ] } ]')
        $warnings = $null
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -WarningVariable warnings 3>$null 6>$null
        @($warnings | Where-Object { "$_" -like "source-nested-skipped: 'history' was skipped in 2 record(s)*" }).Count | Should -Be 1
        $report = Get-Content -Raw -LiteralPath $result.ReportPath | ConvertFrom-Json
        $report.source.format | Should -Be 'json'
        $report.source.skippedNested[0].name | Should -Be 'history'
        $report.source.skippedNested[0].records | Should -Be 2
        $report.notes -join ' ' | Should -BeLike "*'history' in the source was not imported: it holds nested content in 2 record(s).*"
        Test-Json -Json (Get-Content -Raw $result.ReportPath) -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
        $result.Valid | Should -Be 2
    }

    It 'reads records below a record path given on the command line and shows JSON locators' {
        $result = Import-SPListData -Path (Join-Path $json 'wrapper.json') -RecordPath 'export.projects' -SiteUrl $siteUrl -List 'Projects' `
            -ReportDirectory $reports -Mapping @{ status = $null; title = 'Title' } 6>$null
        $result.Valid | Should -Be 5
        $report = Get-Content -Raw -LiteralPath $result.ReportPath | ConvertFrom-Json
        $report.records[4].locator.display | Should -Be 'wrapper.json, $.export.projects[4]'
        $report.options.source.recordPath | Should -Be 'export.projects'
    }
}
