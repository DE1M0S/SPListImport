# Unit tests for matching records to existing items and update planning
# (item-update; record-validation as changed by add-upsert). The target list
# is mocked; Get-PnPListItem answers CAML <In> queries from $script:ListItems.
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
        param([int] $Row, [System.Collections.IDictionary] $Values = [ordered]@{})
        $record = & (Get-Module SPListImport) { param($R) New-SourceRecord -Source 'tasks.csv' -Display "tasks.csv, row $R" } $Row
        $ordered = [ordered]@{}
        foreach ($key in $Values.Keys) { if ($null -ne $Values[$key]) { $ordered[$key] = $Values[$key] } }
        $record.Values = $ordered
        $record
    }

    function New-Item([int] $Id, [hashtable] $Values) {
        $fieldValues = @{ ID = $Id }
        foreach ($key in $Values.Keys) { $fieldValues[$key] = $Values[$key] }
        [pscustomobject]@{ Id = $Id; FieldValues = $fieldValues }
    }

    function New-UpdateContext {
        param([object[]] $Fields, [object[]] $Records, [string[]] $Mapped, [string] $Mode = 'upsert', [string[]] $Keys = @('Code'),
            [switch] $Execute, [int] $ItemCount = 10)
        $bound = @{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Tasks'; WriteMode = $Mode }
        if ($Keys) { $bound.KeyFields = $Keys }
        if ($Execute) { $bound.Execute = $true }
        $options = & (Get-Module SPListImport) { param($O) Get-ImportOption -BoundParameters $O } $bound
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

Describe 'Matching records to items (item-update)' {
    BeforeEach {
        $script:ListItems = @()
        $script:Queries = [System.Collections.Generic.List[string]]::new()
        Mock -ModuleName SPListImport Get-PnPListItem {
            $script:Queries.Add($Query)
            $wanted = @([regex]::Matches($Query, "<Value Type='[^']+'[^>]*>([^<]*)</Value>") | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() })
            $key = [regex]::Match($Query, "<In><FieldRef Name='([^']+)'").Groups[1].Value
            $script:ListItems | Where-Object { "$($_.FieldValues[$key])".Trim().ToLowerInvariant() -in $wanted }
        }
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'Invoke-PnPBatch') {
            Mock -ModuleName SPListImport $command {}
        }
        $script:fields = @(
            New-Field Title -Property @{ Required = $true }
            New-Field Code -Property @{ Indexed = $true }
            New-Field Year Integer
            New-Field Status Choice -Property @{ Choices = @('Open', 'Done') }
        )
    }

    AfterEach {
        # Matching only reads the list.
        foreach ($command in 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'Invoke-PnPBatch') {
            Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly
        }
    }

    Context 'key field checks (task 2.1)' {
        It 'stops when a key field is not mapped, naming it' {
            $context = New-UpdateContext -Fields $fields -Records @(New-Record 2 @{ Title = 'A' }) -Mapped Title, Status
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.KeyFieldInvalid*' -ExpectedMessage "*'Code' is not a target field*"
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 0 -Exactly
        }

        It 'stops for a <Type> key field, naming it and the supported types' -ForEach @(
            @{ Type = 'User'; Property = @{} }
            @{ Type = 'MultiChoice'; Property = @{ Choices = @('A') } }
            @{ Type = 'Choice'; Property = @{ AllowMultipleValues = $true } }
            @{ Type = 'DateTime'; Property = @{} }
        ) {
            $owner = New-Field Owner $Type -Property $Property
            $context = New-UpdateContext -Fields @($fields + $owner) -Records @(New-Record 2 @{ Title = 'A' }) -Keys Owner
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.KeyFieldInvalid*' -ExpectedMessage "*'Owner'*Text, Number, Integer or single-value Choice*"
        }

        It 'stops when the first key field is not indexed and the list is above the threshold' {
            $context = New-UpdateContext -Fields $fields -Records @(New-Record 2 @{ Title = 'A'; Year = 2026 }) -Keys Year -ItemCount 6000
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.KeyFieldNotIndexed*' -ExpectedMessage "*'Year' is not indexed*"
        }

        It 'does not check key fields in an insert run' {
            $context = New-UpdateContext -Fields $fields -Records @(New-Record 2 @{ Title = 'A' }) -Mode insert -Keys Owner
            Invoke-Validation $context
            $context.Records[0].Status | Should -Be 'Valid'
            $context.Records[0].Action | Should -Be 'Create'
        }
    }

    Context 'matching (task 2.2)' {
        It 'matches a composite key to the one right item, ignoring case' {
            $script:ListItems = @(
                New-Item 7 @{ Code = 'P-7'; Year = 2025; Title = 'Old'; Status = 'Open' }
                New-Item 8 @{ Code = 'P-7'; Year = 2026; Title = 'New'; Status = 'Open' }
            )
            $record = New-Record 2 ([ordered]@{ Title = 'New'; Code = 'p-7'; Year = [decimal] 2026; Status = 'Done' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record) -Keys Code, Year)
            $record.Action | Should -Be 'Update'
            $record.ItemId | Should -Be 8
            $record.Current['Title'] | Should -Be 'New'
        }

        It 'asks for ID, the key fields and the mapped fields' {
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-1' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record) -Mapped Title, Code, Status)
            $script:Queries[0] | Should -BeLike "*<ViewFields><FieldRef Name='ID'/><FieldRef Name='Code'/><FieldRef Name='Title'/><FieldRef Name='Status'/></ViewFields>*"
        }

        It 'sends 1,200 distinct keys as 3 queries' {
            $records = @(1..1200 | ForEach-Object { New-Record ($_ + 1) ([ordered]@{ Title = "T$_"; Code = "C-$_" }) })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records $records)
            $script:Queries.Count | Should -Be 3
            @($records | Where-Object Action -EQ 'Create').Count | Should -Be 1200
        }
    }

    Context 'key errors (task 2.3)' {
        It 'reports key-value-missing for an empty key field' {
            $record = New-Record 2 ([ordered]@{ Title = 'A' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be @('key-value-missing')
            $record.Status | Should -Be 'Invalid'
        }

        It 'reports key-duplicate-in-source on both records, each naming the other' {
            $first = New-Record 4 ([ordered]@{ Title = 'A'; Code = 'P-7' })
            $second = New-Record 9 ([ordered]@{ Title = 'B'; Code = 'p-7 ' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($first, $second))
            Get-Code $first | Should -Be @('key-duplicate-in-source')
            $first.Issues[0].Message | Should -BeLike '*row 9*'
            $second.Issues[0].Message | Should -BeLike '*row 4*'
            $first.Status, $second.Status | Should -Be @('Invalid', 'Invalid')
        }

        It 'reports key-ambiguous when two items match' {
            $script:ListItems = @(New-Item 3 @{ Code = 'P-7' }; New-Item 5 @{ Code = 'P-7' })
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-7' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record))
            Get-Code $record | Should -Be @('key-ambiguous')
            $record.Issues[0].Message | Should -BeLike '*3, 5*'
            $record.Action | Should -BeNullOrEmpty
        }

        It 'reports key-not-found in an update run and creates nothing' {
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-9' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record) -Mode update)
            Get-Code $record | Should -Be @('key-not-found')
            $record.Status | Should -Be 'Invalid'
        }

        It 'validates an unmatched record of an upsert run as a new item' {
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-9' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record))
            $record.Status | Should -Be 'Valid'
            $record.Action | Should -Be 'Create'
            $record.ItemId | Should -BeNullOrEmpty
        }
    }

    Context 'rules that depend on the action (task 2.4)' {
        It 'does not stop an executing update run when a required field is not mapped' {
            $script:ListItems = @(New-Item 4 @{ Code = 'P-1'; Title = 'Alpha'; Status = 'Open' })
            $record = New-Record 2 ([ordered]@{ Code = 'P-1'; Status = 'Done' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record) -Mapped Code, Status -Mode update -Execute)
            $record.Status | Should -Be 'Valid'
            @($record.Changes.Field) | Should -Be @('Status')
        }

        It 'makes only the record to create invalid in an upsert with an unmapped required field' {
            $script:ListItems = @(New-Item 4 @{ Code = 'P-1'; Title = 'Alpha'; Status = 'Open' })
            $matching = New-Record 2 ([ordered]@{ Code = 'P-1'; Status = 'Done' })
            $new = New-Record 3 ([ordered]@{ Code = 'P-2'; Status = 'Open' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($matching, $new) -Mapped Code, Status -Execute)
            $matching.Status | Should -Be 'Valid'
            Get-Code $new | Should -Be @('required-value-missing')
            $new.Status | Should -Be 'Invalid'
        }

        It 'still stops an executing insert run when a required field is not mapped' {
            $context = New-UpdateContext -Fields $fields -Records @(New-Record 2 ([ordered]@{ Code = 'P-1' })) -Mapped Code -Mode insert -Keys @() -Execute
            { Invoke-Validation $context } | Should -Throw -ErrorId 'SPListImport.RequiredFieldUnmapped*'
        }

        It 'accepts an empty required cell in an update; the item keeps its title' {
            $script:ListItems = @(New-Item 4 @{ Code = 'P-1'; Title = 'Alpha'; Status = 'Open' })
            $record = New-Record 2 ([ordered]@{ Code = 'P-1'; Status = 'Done' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record) -Mode update)
            $record.Status | Should -Be 'Valid'
            @($record.Changes.Field) | Should -Not -Contain 'Title'
        }

        It 'does not report unique-exists-in-list for the value of the matched item itself' {
            $unique = @(New-Field Title; New-Field Code -Property @{ Indexed = $true; EnforceUniqueValues = $true }; New-Field Status)
            $script:ListItems = @(New-Item 17 @{ Code = 'P-7'; Title = 'A'; Status = 'Open' })
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-7'; Status = 'Done' })
            Invoke-Validation (New-UpdateContext -Fields $unique -Records @($record))
            Get-Code $record | Should -BeNullOrEmpty
            $record.ItemId | Should -Be 17
        }

        It 'still reports unique-exists-in-list when another item holds the value' {
            $unique = @(New-Field Title; New-Field Code -Property @{ Indexed = $true }; New-Field Ref -Property @{ EnforceUniqueValues = $true })
            $script:ListItems = @(New-Item 17 @{ Code = 'P-7'; Ref = 'R1' }; New-Item 18 @{ Code = 'P-8'; Ref = 'R2' })
            $record = New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-7'; Ref = 'R2' })
            Invoke-Validation (New-UpdateContext -Fields $unique -Records @($record))
            Get-Code $record | Should -Be @('unique-exists-in-list')
        }
    }

    Context 'changes and Unchanged (task 2.5)' {
        It 'keeps the value of an empty cell and changes the others' {
            $due = New-Field Due DateTime
            $script:ListItems = @(New-Item 17 @{ Code = 'P-7'; Title = 'A'; Status = 'Open'; Due = [datetime]::new(2026, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc) })
            $record = New-Record 4 ([ordered]@{ Title = 'A'; Code = 'P-7'; Due = '2026-03-01T00:00:00Z' })
            Invoke-Validation (New-UpdateContext -Fields @($fields + $due) -Records @($record))
            @($record.Changes.Field) | Should -Be @('Due')
            $record.Changes[0].New | Should -Be '2026-03-01T00:00:00Z'
        }

        It 'drops equal values in each comparison form' {
            $more = @(
                New-Field Amount Number; New-Field Flag Boolean; New-Field Due DateTime
                New-Field Tags MultiChoice -Property @{ Choices = @('a', 'b') }; New-Field Owner User; New-Field Customer Lookup
            )
            $script:ListItems = @(New-Item 17 @{
                    Code = 'P-7'; Title = 'A'; Status = 'Open'; Amount = [double] 1234.5; Flag = $true
                    Due = [datetime]::new(2026, 3, 1, 8, 0, 0, [System.DateTimeKind]::Utc); Tags = [string[]] @('b', 'a')
                    Owner = [pscustomobject]@{ LookupId = 12; LookupValue = 'Adele Vance' }; Customer = [pscustomobject]@{ LookupId = 3; LookupValue = 'Contoso' }
                })
            $record = New-Record 4 ([ordered]@{
                    Title = 'A'; Code = 'P-7'; Status = 'Open'; Amount = [decimal] 1234.50; Flag = $true; Due = '2026-03-01T08:00:00Z'
                    Tags = [object[]] @('a', 'b'); Owner = 12; Customer = [pscustomobject]@{ LookupId = 3 }
                })
            Invoke-Validation (New-UpdateContext -Fields @($fields + $more) -Records @($record))
            $record.Changes.Count | Should -Be 0
            $record.Status | Should -Be 'Unchanged'
        }

        It 'counts a case change in text as a change' {
            $script:ListItems = @(New-Item 17 @{ Code = 'P-7'; Title = 'alpha' })
            $record = New-Record 4 ([ordered]@{ Title = 'Alpha'; Code = 'P-7' })
            Invoke-Validation (New-UpdateContext -Fields $fields -Records @($record))
            @($record.Changes.Field) | Should -Be @('Title')
            $record.Changes[0].Old | Should -Be 'alpha'
        }

        It 'counts a value it cannot compare reliably as changed (<Type>)' -ForEach @(
            @{ Type = 'URL'; Old = [pscustomobject]@{ Url = 'https://contoso.example.com'; Description = 'x' }; New = 'https://contoso.example.com' }
            @{ Type = 'TaxonomyFieldType'; Old = [pscustomobject]@{ Label = 'Germany'; TermGuid = '0f8f5a2c-6c3e-4f63-9a51-3d1c2b4a5e6f' }; New = 'Germany|0f8f5a2c-6c3e-4f63-9a51-3d1c2b4a5e6f' }
        ) {
            $extra = New-Field Extra $Type
            $script:ListItems = @(New-Item 17 @{ Code = 'P-7'; Title = 'A'; Extra = $Old })
            $record = New-Record 4 ([ordered]@{ Title = 'A'; Code = 'P-7'; Extra = $New })
            Invoke-Validation (New-UpdateContext -Fields @($fields + $extra) -Records @($record))
            @($record.Changes.Field) | Should -Be @('Extra')
            $record.Status | Should -Be 'Valid'
        }

        It 'makes every record Unchanged when the same file is imported again' {
            $script:ListItems = @(
                New-Item 1 @{ Code = 'P-1'; Title = 'A'; Status = 'Open' }
                New-Item 2 @{ Code = 'P-2'; Title = 'B'; Status = 'Done' }
            )
            $records = @(
                New-Record 2 ([ordered]@{ Title = 'A'; Code = 'P-1'; Status = 'Open' })
                New-Record 3 ([ordered]@{ Title = 'B'; Code = 'P-2'; Status = 'Done' })
            )
            Invoke-Validation (New-UpdateContext -Fields $fields -Records $records)
            @($records.Status) | Should -Be @('Unchanged', 'Unchanged')
            @($records.ItemId) | Should -Be @(1, 2)
        }
    }
}
