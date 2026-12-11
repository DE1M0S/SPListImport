BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
}

Describe 'Source record model' {
    It 'keeps locator parts and fields in order' {
        InModuleScope SPListImport {
            $record = New-SourceRecord -Source 'projects.xlsx' -Display 'projects.xlsx, worksheet Import, row 17' `
                -Parts ([ordered]@{ worksheet = 'Import'; row = 17 })
            foreach ($name in 'Title', 'Amount', 'Owner', 'Start') { Set-SourceRecordField -Record $record -Name $name -RawValue "v-$name" }

            @($record.Fields.Keys) | Should -Be @('Title', 'Amount', 'Owner', 'Start')
            @($record.Fields.Values) | Should -Be @('v-Title', 'v-Amount', 'v-Owner', 'v-Start')
            $record.Locator.Source | Should -Be 'projects.xlsx'
            $record.Locator.Display | Should -Be 'projects.xlsx, worksheet Import, row 17'
            $record.Locator.Parts.worksheet | Should -Be 'Import'
            $record.Locator.Parts.row | Should -Be 17
            $record.Issues.Count | Should -Be 0
            $record.Status | Should -BeNullOrEmpty
        }
    }
}

Describe 'Value normalization to neutral kinds' {
    It 'turns <Name> into null' -ForEach @(
        @{ Name = 'null'; Raw = $null }
        @{ Name = 'an empty string'; Raw = '' }
        @{ Name = 'a whitespace-only string'; Raw = "  `t " }
        @{ Name = 'DBNull'; Raw = [System.DBNull]::Value }
        @{ Name = 'an empty list'; Raw = @() }
    ) {
        InModuleScope SPListImport -Parameters @{ Raw = $Raw } {
            $result = ConvertTo-SourceValue -InputObject $Raw
            $result.Value | Should -BeNullOrEmpty
            $result.Code | Should -BeNullOrEmpty
        }
    }

    It 'keeps strings as strings, including 0042 and surrounding spaces' {
        InModuleScope SPListImport {
            (ConvertTo-SourceValue -InputObject '0042').Value | Should -BeExactly '0042'
            (ConvertTo-SourceValue -InputObject '0042').Value | Should -BeOfType ([string])
            (ConvertTo-SourceValue -InputObject ' a b ').Value | Should -BeExactly ' a b '
            (ConvertTo-SourceValue -InputObject 'TRUE').Value | Should -BeOfType ([string])
        }
    }

    It 'turns a double 0.1 into decimal 0.1 without binary noise' {
        InModuleScope SPListImport {
            $result = ConvertTo-SourceValue -InputObject ([double] 0.1)
            $result.Value | Should -BeOfType ([decimal])
            $result.Value | Should -Be 0.1d
            (ConvertTo-SourceValue -InputObject (0.1 + 0.2)).Value | Should -Be 0.3d
        }
    }

    It 'turns integer types into decimal' -ForEach @(
        @{ Raw = [int] 42 }, @{ Raw = [long] 9007199254740993 }, @{ Raw = [byte] 7 }, @{ Raw = [decimal] 12.5 }
    ) {
        InModuleScope SPListImport -Parameters @{ Raw = $Raw } {
            $result = ConvertTo-SourceValue -InputObject $Raw
            $result.Value | Should -BeOfType ([decimal])
            $result.Value | Should -Be ([decimal] $Raw)
        }
    }

    It 'keeps booleans and date-times without shifting the time' {
        InModuleScope SPListImport {
            (ConvertTo-SourceValue -InputObject $true).Value | Should -BeTrue
            $date = [datetime]::new(2024, 3, 1, 14, 30, 0, [System.DateTimeKind]::Unspecified)
            $result = (ConvertTo-SourceValue -InputObject $date).Value
            $result | Should -Be $date
            $result.Kind | Should -Be 'Unspecified'
            $offset = [datetimeoffset]::new(2024, 3, 1, 14, 30, 0, [timespan]::FromHours(2))
            (ConvertTo-SourceValue -InputObject $offset).Value | Should -Be $offset
        }
    }

    It 'turns a list into an array of non-null scalars' {
        InModuleScope SPListImport {
            $result = (ConvertTo-SourceValue -InputObject @('Red', $null, ' ', 2, $true)).Value
            , $result | Should -BeOfType ([object[]])
            $result | Should -Be @('Red', 2, $true)
            $result[1] | Should -BeOfType ([decimal])
        }
    }

    It 'reports <Name> as a read issue with code <Code>' -ForEach @(
        @{ Name = 'a number beyond decimal range'; Raw = [double] 1e30; Code = 'read-number-out-of-range' }
        @{ Name = 'NaN'; Raw = [double]::NaN; Code = 'read-number-not-finite' }
        @{ Name = 'infinity'; Raw = [double]::PositiveInfinity; Code = 'read-number-not-finite' }
        @{ Name = 'a nested list'; Raw = @(, @(1, 2)); Code = 'read-list-item-unsupported' }
        @{ Name = 'an object'; Raw = @{ a = 1 }; Code = 'read-value-unsupported' }
        @{ Name = 'a time span'; Raw = [timespan]::FromMinutes(5); Code = 'read-value-unsupported' }
    ) {
        InModuleScope SPListImport -Parameters @{ Raw = $Raw; Code = $Code } {
            $record = New-SourceRecord -Source 'a.json' -Display 'a.json, record 1'
            Set-SourceRecordField -Record $record -Name 'Value' -RawValue $Raw

            $record.Fields['Value'] | Should -BeNullOrEmpty
            $record.Issues.Count | Should -Be 1
            $record.Issues[0].Code | Should -Be $Code
            $record.Issues[0].Field | Should -Be 'Value'
            $record.Issues[0].Severity | Should -Be 'Error'
        }
    }

    It 'never puts the value into the issue message' {
        InModuleScope SPListImport {
            $record = New-SourceRecord -Source 'a.json' -Display 'a.json, record 1'
            Set-SourceRecordField -Record $record -Name 'Secret' -RawValue @{ password = 'hunter2' }
            $record.Issues[0].Message | Should -Not -BeLike '*hunter2*'
        }
    }
}

Describe 'Duplicate field names' {
    It 'fails and names both duplicates with their positions' {
        InModuleScope SPListImport {
            { Assert-UniqueSourceFieldName -Name 'Title', 'Owner', 'title ' -Source 'projects.csv' } |
                Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' -ExpectedMessage "*'Title' (position 1) and 'title' (position 3)*"
        }
    }

    It 'returns trimmed names in order when they are unique' {
        InModuleScope SPListImport {
            Assert-UniqueSourceFieldName -Name ' Title', 'Owner ', 'Budget' | Should -Be @('Title', 'Owner', 'Budget')
        }
    }
}

Describe 'Field paths (change add-nested-field-paths)' {
    Context 'skipped where others deliver (task 1.1, D5)' {
        It '<Path> is delivered by <Fields>: <Expected>' -ForEach @(
            @{ Path = 'history'; Fields = @('title', 'history'); Expected = $true }
            @{ Path = 'history'; Fields = @('title', 'history.at'); Expected = $true }
            @{ Path = 'history'; Fields = @('title', 'historyNote'); Expected = $false }
            @{ Path = 'history'; Fields = @('History'); Expected = $false }
            @{ Path = 'owner.roles'; Fields = @('owner', 'owner.mail', 'owner.roles.name'); Expected = $true }
            @{ Path = 'owner.roles'; Fields = @('owner', 'owner.mail'); Expected = $false }
            @{ Path = 'phase'; Fields = @(); Expected = $false }
        ) {
            InModuleScope SPListImport -Parameters @{ P = $Path; F = [string[]] $Fields } {
                Test-SourcePathDelivered -Path $P -FieldName $F
            } | Should -Be $Expected
        }
    }

    Context 'origin-aware collision check (task 1.2, D4)' {
        It 'returns $true only the first time a name is seen with the same shape' {
            InModuleScope SPListImport {
                $index = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
                Register-SourceFieldPath -Index $index -Name 'owner.mail' -Shape '5,4' | Should -BeTrue
                Register-SourceFieldPath -Index $index -Name 'owner.mail' -Shape '5,4' | Should -BeFalse
                Register-SourceFieldPath -Index $index -Name 'title' -Shape '5' | Should -BeTrue
            }
        }

        It 'fails when a literal name and a path form the same field name, and names both' {
            InModuleScope SPListImport {
                $index = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
                $null = Register-SourceFieldPath -Index $index -Name 'owner.mail' -Shape '10' -Source 'projects.json'
                { Register-SourceFieldPath -Index $index -Name 'owner.mail' -Shape '5,4' -Source 'projects.json' } |
                    Should -Throw -ErrorId 'SPListImport.DuplicateFieldName' `
                        -ExpectedMessage "Duplicate field names in 'projects.json': the field 'owner.mail' comes from the name 'owner.mail' and from the path 'owner' > 'mail'. Rename one of them in the source."
            }
        }

        It 'describes paths that split a dotted name differently' {
            InModuleScope SPListImport {
                Get-SourcePathText -Name 'a.b.c' -Shape '3,1' | Should -Be "the path 'a.b' > 'c'"
                Get-SourcePathText -Name 'a.b.c' -Shape '1,3' | Should -Be "the path 'a' > 'b.c'"
                Get-SourcePathText -Name 'owner.@id' -Shape '5,3' | Should -Be "the path 'owner' > '@id'"
            }
        }
    }
}

Describe 'Empty records and read statistics' {
    It 'counts 10 rows with 1 empty and 1 with an issue as 10/1/1/8' {
        InModuleScope SPListImport {
            $records = foreach ($row in 1..10) {
                $record = New-SourceRecord -Source 'a.csv' -Display "a.csv, line $($row + 1)"
                $raw = switch ($row) { 4 { '  ' } 7 { [double]::NaN } default { "Row $row" } }
                Set-SourceRecordField -Record $record -Name 'Title' -RawValue $raw
                Set-SourceRecordField -Record $record -Name 'Notes' -RawValue $null
                $record
            }

            Test-SourceRecordEmpty -Record $records[3] | Should -BeTrue
            Test-SourceRecordEmpty -Record $records[6] | Should -BeFalse -Because 'a record with a read issue is invalid, not empty'

            $statistic = Get-SourceReadStatistic -Record $records
            $statistic.Read | Should -Be 10
            $statistic.Empty | Should -Be 1
            $statistic.WithIssues | Should -Be 1
            $statistic.Candidates | Should -Be 8
        }
    }
}
