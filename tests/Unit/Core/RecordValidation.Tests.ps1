# Unit tests for record validation (record-validation). The target list is
# mocked; Get-PnPListItem answers CAML <In> queries from $script:ListItems.
# Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    function New-Field {
        param([string] $InternalName, [string] $Type = 'Text', [hashtable] $Property = @{})
        $field = [ordered]@{
            InternalName = $InternalName; DisplayName = $InternalName; Type = $Type; Required = $false; Writable = $true
            DefaultValue = $null; MaxLength = $null; MinimumValue = $null; MaximumValue = $null; Choices = $null
            EnforceUniqueValues = $false; Indexed = $false; AllowMultipleValues = $false
        }
        foreach ($key in $Property.Keys) { $field[$key] = $Property[$key] }
        [pscustomobject] $field
    }

    function New-Record {
        param([int] $Row, [System.Collections.IDictionary] $Values = [ordered]@{}, [string] $Status)
        $record = & (Get-Module SPListImport) { param($R) New-SourceRecord -Source 'tasks.csv' -Display "tasks.csv, row $R" } $Row
        $ordered = [ordered]@{}
        foreach ($key in $Values.Keys) { $ordered[$key] = $Values[$key] }
        $record.Values = $ordered
        if ($Status) { $record.Status = $Status }
        $record
    }

    function Add-Issue($Record, [string] $Code, [string] $Field, [string] $Severity = 'Error') {
        & (Get-Module SPListImport) { param($R, $C, $F, $S) Add-SourceRecordIssue -Record $R -Code $C -Field $F -Severity $S -Message 'test issue' } $Record $Code $Field $Severity
    }

    function New-ValidationContext {
        param([object[]] $Fields, [object[]] $Records, [string[]] $Mapped, [hashtable] $Bound = @{}, [switch] $Execute, [int] $ItemCount = 10)
        if ($Execute) { $Bound = $Bound + @{ Execute = $true } }
        $options = & (Get-Module SPListImport) {
            param($O) Get-ImportOption -BoundParameters (@{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Tasks' } + $O)
        } $Bound
        if (-not $Mapped) { $Mapped = @($Fields | ForEach-Object InternalName) }
        $rows = @(foreach ($name in $Mapped) { [pscustomobject]@{ SourceField = "src$name"; TargetInternalName = $name; TargetType = 'x' } })
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($record in $Records) { $list.Add($record) }
        @{
            Options = $options; Records = $list; Connection = $null; IsDryRun = -not $Execute
            Mapping = [pscustomobject]@{ Rows = $rows }
            Schema  = [pscustomobject]@{ List = [pscustomobject]@{ Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; Title = 'Tasks'; ItemCount = $ItemCount }; Fields = $Fields }
        }
    }

    function Invoke-Validation($Context) {
        & (Get-Module SPListImport) { param($C) Test-ImportRecord -Context $C } $Context 6>$null
    }

    function Get-Code($Record) { @($Record.Issues | ForEach-Object Code) }
}

Describe 'Record validation' {
    BeforeEach {
        $script:ListItems = @()
        $script:Queries = [System.Collections.Generic.List[string]]::new()
        Mock -ModuleName SPListImport Get-PnPListItem {
            $script:Queries.Add($Query)
            $wanted = @([regex]::Matches($Query, "<Value Type='[^']+'[^>]*>([^<]*)</Value>") | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() })
            $key = [regex]::Match($Query, "<In><FieldRef Name='([^']+)'").Groups[1].Value
            $script:ListItems | Where-Object {
                $value = $_.FieldValues[$key]
                if ($null -ne $value -and $value.PSObject.Properties['LookupId']) { $value = $value.LookupId }
                if ($value -is [datetime]) { $value = $value.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }
                "$value".Trim().ToLowerInvariant() -in $wanted
            }
        }
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'Invoke-PnPBatch') {
            Mock -ModuleName SPListImport $command {}
        }
    }

    AfterEach {
        # Validation only reads the target list.
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'Invoke-PnPBatch') {
            Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly
        }
    }

    Context 'statuses and complete issue lists' {
        BeforeAll {
            $script:fields = @(
                New-Field Title -Property @{ Required = $true }
                New-Field DueDate DateTime
                New-Field Status Choice -Property @{ Choices = @('Open', 'Closed') }
            )
        }

        It 'reports both problems of a record, and makes it Invalid' {
            $record = New-Record 2 ([ordered]@{ Status = 'Open' })
            Add-Issue $record 'date-invalid' 'DueDate'
            $context = New-ValidationContext -Fields $fields -Records @($record)
            Invoke-Validation $context

            Get-Code $record | Should -Be @('date-invalid', 'required-value-missing')
            $record.Status | Should -Be 'Invalid'
        }

        It 'keeps a record with warnings only Valid' {
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Status = 'Paused' })
            Add-Issue $record 'choice-fill-in' 'Status' 'Warning'
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            $record.Status | Should -Be 'Valid'
        }

        It 'leaves empty records Empty and adds no issue' {
            $record = New-Record 2 -Status 'Empty'
            $record.Values = $null
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            $record.Status | Should -Be 'Empty'
            $record.Issues | Should -BeNullOrEmpty
        }

        It 'makes a record with a read error Invalid' {
            $record = New-Record 2 ([ordered]@{ Title = 'A' })
            Add-Issue $record 'read-cell-error' $null
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            $record.Status | Should -Be 'Invalid'
        }

        It 'does not add required-value-missing when the value failed to convert' {
            $record = New-Record 2 ([ordered]@{ Status = 'Open' })
            Add-Issue $record 'text-line-break' 'Title'
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be @('text-line-break')
        }

        It 'finds the invalid last record of 1,000 before anything is written' {
            $records = @(foreach ($row in 1..1000) { New-Record $row ([ordered]@{ Title = "Task $row" }) })
            $records[999].Values.Remove('Title')
            $context = New-ValidationContext -Fields $fields -Records $records
            $information = @(& (Get-Module SPListImport) { param($C) Test-ImportRecord -Context $C } $context 6>&1)

            $records[999].Status | Should -Be 'Invalid'
            @($records | Where-Object Status -EQ 'Valid').Count | Should -Be 999
            "$($information[-1].MessageData)" | Should -Be 'Validated 1000 record(s): 999 valid, 1 invalid, 0 empty.'
        }
    }

    Context 'import-level checks' {
        It 'stops on a mapped field that is not writable, naming it' {
            $fields = @(New-Field Title; New-Field Total Calculated -Property @{ Writable = $false })
            $context = New-ValidationContext -Fields $fields -Records @(New-Record 2 ([ordered]@{ Title = 'A' }))
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.MappedFieldNotWritable' -ExpectedMessage "*'Total'*"
        }

        It 'stops a real import on an unmapped required field without default, naming it' {
            $fields = @(New-Field Title -Property @{ Required = $true }; New-Field Code)
            $context = New-ValidationContext -Fields $fields -Records @(New-Record 2 ([ordered]@{ Code = 'P-1' })) -Mapped 'Code' -Execute
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.RequiredFieldUnmapped' -ExpectedMessage "*'Title'*"
        }

        It 'reports an unmapped required field without default on every record of a dry run' {
            $fields = @(New-Field Title -Property @{ Required = $true }; New-Field Code)
            $records = @(New-Record 2 ([ordered]@{ Code = 'P-1' }); New-Record 3 ([ordered]@{ Code = 'P-2' }); New-Record 4 -Status 'Empty')
            Invoke-Validation (New-ValidationContext -Fields $fields -Records $records -Mapped 'Code')

            foreach ($record in $records[0..1]) {
                Get-Code $record | Should -Be 'required-value-missing'
                $record.Issues[0].Field | Should -Be 'Title'
                $record.Status | Should -Be 'Invalid'
            }
            $records[2].Status | Should -Be 'Empty'
        }

        It 'does not stop for an unmapped required field with a default value' {
            $fields = @(New-Field Status Choice -Property @{ Required = $true; DefaultValue = 'New' }; New-Field Code)
            $record = New-Record 2 ([ordered]@{ Code = 'P-1' })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record) -Mapped 'Code' -Execute)
            $record.Status | Should -Be 'Valid'
        }

        It 'stops when duplicateCheckFields names a field that is not mapped' {
            $fields = @(New-Field Title; New-Field Code)
            $context = New-ValidationContext -Fields $fields -Records @() -Mapped 'Title' -Bound @{ DuplicateCheckFields = @('Code') }
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.DuplicateCheckFieldInvalid' -ExpectedMessage "*'Code'*"
        }
    }

    Context 'record checks' {
        It 'reports required-value-missing for an empty required field without default' {
            $fields = @(New-Field Title -Property @{ Required = $true })
            $record = New-Record 2
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be 'required-value-missing'
            $record.Issues[0].Field | Should -Be 'Title'
        }

        It 'accepts an empty required field with a default value' {
            $fields = @(New-Field Status Choice -Property @{ Required = $true; DefaultValue = 'New' })
            $record = New-Record 2
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            $record.Issues | Should -BeNullOrEmpty
            $record.Status | Should -Be 'Valid'
        }

        It 'reports text-too-long with the maximum and the actual length' {
            $fields = @(New-Field Title -Property @{ MaxLength = [decimal] 50 })
            $record = New-Record 2 ([ordered]@{ Title = 'x' * 60 })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be 'text-too-long'
            $record.Issues[0].Message | Should -BeLike '*60 characters; the maximum is 50*'
            $record.Issues[0].Value | Should -Be ('x' * 60)
        }

        It 'uses 255 as the maximum when a Text field states none' {
            $fields = @(New-Field Title)
            $ok = New-Record 2 ([ordered]@{ Title = 'x' * 255 })
            $long = New-Record 3 ([ordered]@{ Title = 'x' * 256 })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($ok, $long))
            $ok.Status | Should -Be 'Valid'
            Get-Code $long | Should -Be 'text-too-long'
        }

        It 'reports a Choice fill-in value over 255 characters, but not a defined choice' {
            $long = 'y' * 256
            $fields = @(New-Field Tags MultiChoice -Property @{ Choices = @('Red', $long) })
            $defined = New-Record 2 ([ordered]@{ Tags = @('Red', $long) })
            $fillIn = New-Record 3 ([ordered]@{ Tags = @('Red', ('z' * 256)) })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($defined, $fillIn))
            $defined.Status | Should -Be 'Valid'
            Get-Code $fillIn | Should -Be 'text-too-long'
            $fillIn.Issues[0].Message | Should -BeLike '*256 characters; the maximum is 255*'
        }

        It 'reports number-out-of-range for <Value> with the range <Range>' -ForEach @(
            @{ Value = -3.0; Min = 0; Max = $null; Range = 'at least 0' }
            @{ Value = 101.5; Min = 0; Max = 100; Range = 'from 0 to 100' }
            @{ Value = 7; Min = $null; Max = 5; Range = 'at most 5' }
        ) {
            $fields = @(New-Field Quantity Number -Property @{ MinimumValue = $Min; MaximumValue = $Max })
            $record = New-Record 2 ([ordered]@{ Quantity = $Value })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be 'number-out-of-range'
            $record.Issues[0].Message | Should -BeLike "*allowed is $Range."
        }

        It 'accepts numbers on the range limits' {
            $fields = @(New-Field Quantity Integer -Property @{ MinimumValue = [decimal] 0; MaximumValue = [decimal] 100 })
            $records = @(New-Record 2 ([ordered]@{ Quantity = 0 }); New-Record 3 ([ordered]@{ Quantity = 100 }))
            Invoke-Validation (New-ValidationContext -Fields $fields -Records $records)
            @($records.Status) | Should -Be @('Valid', 'Valid')
        }
    }

    Context 'unique values' {
        BeforeAll {
            $script:uniqueFields = @(New-Field Title; New-Field Code -Property @{ EnforceUniqueValues = $true; Indexed = $true })
        }

        It 'marks both records with the same value invalid, each naming the other row' {
            $records = foreach ($row in 2..10) { New-Record $row ([ordered]@{ Title = "T$row"; Code = "P-$row" }) }
            $records[2].Values['Code'] = 'P-7'    # row 4
            $records[7].Values['Code'] = 'P-7'    # row 9
            $records[5].Values['Code'] = 'P-70'   # row 7, different
            Invoke-Validation (New-ValidationContext -Fields $uniqueFields -Records $records)

            Get-Code $records[2] | Should -Be 'unique-duplicate-in-source'
            $records[2].Issues[0].Message | Should -BeLike '*tasks.csv, row 9.'
            $records[7].Issues[0].Message | Should -BeLike '*tasks.csv, row 4.'
            @($records | Where-Object Status -EQ 'Invalid').Count | Should -Be 2
        }

        It 'treats text values that differ only in case and spaces as equal' {
            $records = @(New-Record 2 ([ordered]@{ Code = 'in progress' }); New-Record 3 ([ordered]@{ Code = 'In Progress ' }))
            Invoke-Validation (New-ValidationContext -Fields $uniqueFields -Records $records)
            @($records.Status) | Should -Be @('Invalid', 'Invalid')
        }

        It 'reports a value that already exists in the list, in the dry run' {
            $script:ListItems = @([pscustomobject]@{ Id = 17; FieldValues = @{ ID = 17; Code = 'P-7' } })
            $records = @(New-Record 2 ([ordered]@{ Code = 'p-7' }); New-Record 3 ([ordered]@{ Code = 'P-8' }))
            Invoke-Validation (New-ValidationContext -Fields $uniqueFields -Records $records)

            Get-Code $records[0] | Should -Be 'unique-exists-in-list'
            $records[0].Issues[0].Message | Should -BeLike '*item ID 17*'
            $records[1].Status | Should -Be 'Valid'
            $script:Queries[0] | Should -BeLike "*<ViewFields><FieldRef Name='ID'/><FieldRef Name='Code'/></ViewFields>*"
        }

        It 'queries the list in batches of 500 values' {
            $records = @(foreach ($row in 1..1201) { New-Record $row ([ordered]@{ Code = "P-$row" }) })
            Invoke-Validation (New-ValidationContext -Fields $uniqueFields -Records $records)
            $script:Queries.Count | Should -Be 3
            ([regex]::Matches($script:Queries[0], '<Value ')).Count | Should -Be 500
            ([regex]::Matches($script:Queries[2], '<Value ')).Count | Should -Be 201
        }

        It 'compares <Case> the way SharePoint stores them' -ForEach @(
            @{ Case = 'lookups by ID'; Type = 'Lookup'; Converted = 4; Stored = [pscustomobject]@{ LookupId = 4; LookupValue = 'Beta' }; Xml = "*<FieldRef Name='Ref' LookupId='TRUE'/>*<Value Type='Integer'>4</Value>*" }
            @{ Case = 'date-times as UTC'; Type = 'DateTime'; Converted = '2024-03-01T08:00:00Z'; Stored = [datetime]::new(2024, 3, 1, 8, 0, 0, [DateTimeKind]::Utc); Xml = "*<Value Type='DateTime' IncludeTimeValue='TRUE' StorageTZ='TRUE'>2024-03-01T08:00:00Z</Value>*" }
            @{ Case = 'numbers'; Type = 'Number'; Converted = [double] 12.5; Stored = [double] 12.5; Xml = "*<Value Type='Number'>12.5</Value>*" }
        ) {
            $fields = @(New-Field Ref $Type -Property @{ EnforceUniqueValues = $true; Indexed = $true })
            $script:ListItems = @([pscustomobject]@{ Id = 5; FieldValues = @{ ID = 5; Ref = $Stored } })
            $record = New-Record 2 ([ordered]@{ Ref = $Converted })
            Invoke-Validation (New-ValidationContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be 'unique-exists-in-list'
            $script:Queries[0] | Should -BeLike $Xml
        }

        It 'does not query the list when no field enforces unique values' {
            Invoke-Validation (New-ValidationContext -Fields @(New-Field Title) -Records @(New-Record 2 ([ordered]@{ Title = 'A' })))
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 0 -Exactly
        }
    }

    Context 'duplicate detection' {
        BeforeAll {
            $script:dupFields = @(New-Field Title -Property @{ Indexed = $true }; New-Field DueDate DateTime; New-Field Note Note)
            function New-ReImport {
                @(
                    New-Record 2 ([ordered]@{ Title = 'Kickoff'; DueDate = '2024-03-01T08:00:00Z'; Note = 'a' })
                    New-Record 3 ([ordered]@{ Title = 'Review'; DueDate = '2024-03-08T08:00:00Z'; Note = 'b' })
                )
            }
        }

        It 'warns possible-duplicate for every record that matches an existing item, and counts them' {
            $script:ListItems = @(
                [pscustomobject]@{ Id = 31; FieldValues = @{ ID = 31; Title = 'Kickoff'; DueDate = [datetime]::new(2024, 3, 1, 8, 0, 0, [DateTimeKind]::Utc) } }
                [pscustomobject]@{ Id = 32; FieldValues = @{ ID = 32; Title = 'Review'; DueDate = [datetime]::new(2024, 3, 8, 8, 0, 0, [DateTimeKind]::Utc) } }
            )
            $records = New-ReImport
            $context = New-ValidationContext -Fields $dupFields -Records $records -Bound @{ DuplicateCheckFields = @('Title', 'DueDate') }
            $information = @(& (Get-Module SPListImport) { param($C) Test-ImportRecord -Context $C } $context 6>&1)

            foreach ($record in $records) {
                Get-Code $record | Should -Be 'possible-duplicate'
                $record.Issues[0].Severity | Should -Be 'Warning'
                $record.Status | Should -Be 'Valid'
            }
            $records[0].Issues[0].Message | Should -BeLike "*'Title', 'DueDate'*item ID 31*"
            "$($information[-1].MessageData)" | Should -BeLike '*2 possible duplicate(s).'
            $script:Queries[0] | Should -BeLike "*<FieldRef Name='ID'/><FieldRef Name='Title'/><FieldRef Name='DueDate'/>*<In><FieldRef Name='Title'/>*"
        }

        It 'does not warn when only some of the fields match' {
            $script:ListItems = @([pscustomobject]@{ Id = 31; FieldValues = @{ ID = 31; Title = 'Kickoff'; DueDate = [datetime]::new(2024, 4, 1, 8, 0, 0, [DateTimeKind]::Utc) } })
            $records = New-ReImport
            Invoke-Validation (New-ValidationContext -Fields $dupFields -Records $records -Bound @{ DuplicateCheckFields = @('Title', 'DueDate') })
            $records[0].Issues | Should -BeNullOrEmpty
        }

        It 'warns about records that duplicate each other in the source' {
            $records = @(New-ReImport) + @(New-Record 4 ([ordered]@{ Title = 'kickoff'; DueDate = '2024-03-01T08:00:00Z' }))
            Invoke-Validation (New-ValidationContext -Fields $dupFields -Records $records -Bound @{ DuplicateCheckFields = @('Title', 'DueDate') })
            Get-Code $records[0] | Should -Be 'possible-duplicate'
            $records[0].Issues[0].Message | Should -BeLike '*tasks.csv, row 4.'
            $records[1].Issues | Should -BeNullOrEmpty
        }

        It 'runs no query and warns nothing without duplicateCheckFields, even with identical items' {
            $script:ListItems = @([pscustomobject]@{ Id = 31; FieldValues = @{ ID = 31; Title = 'Kickoff'; DueDate = [datetime]::new(2024, 3, 1, 8, 0, 0, [DateTimeKind]::Utc) } })
            $records = @(New-ReImport) + @(New-ReImport)
            Invoke-Validation (New-ValidationContext -Fields $dupFields -Records $records)
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 0 -Exactly
            @($records | Where-Object { $_.Issues.Count -gt 0 }) | Should -BeNullOrEmpty
        }

        It 'skips the list check with a warning when the first field is not indexed on a large list' {
            $fields = @(New-Field Title; New-Field DueDate DateTime)
            $context = New-ValidationContext -Fields $fields -Records (New-ReImport) -Bound @{ DuplicateCheckFields = @('Title', 'DueDate') } -ItemCount 6000
            $warnings = @(& { Invoke-Validation $context } 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $warnings.Count | Should -Be 1
            "$($warnings[0])" | Should -BeLike "*6000 items*'Title'*not indexed*"
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 0 -Exactly
        }
    }
}
