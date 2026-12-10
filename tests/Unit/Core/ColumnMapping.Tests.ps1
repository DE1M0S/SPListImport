BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    function New-Descriptor {
        param(
            [string] $InternalName,
            [string] $DisplayName = $InternalName,
            [string] $Type = 'Text',
            [bool] $Writable = $true,
            [bool] $Supported = $true,
            [switch] $Required,
            [string] $DefaultValue,
            [string] $ExclusionReason
        )
        [pscustomobject]@{
            InternalName = $InternalName; DisplayName = $DisplayName; Type = $Type
            Writable = $Writable; Supported = $Supported; Required = [bool] $Required
            DefaultValue = if ($DefaultValue) { $DefaultValue } else { $null }
            ExclusionReason = if ($Writable) { $null } elseif ($ExclusionReason) { $ExclusionReason } else { 'read-only' }
        }
    }

    function Invoke-Mapping {
        param([string[]] $Source, [object[]] $Field, [System.Collections.IDictionary] $Manual = @{}, [System.Collections.IDictionary] $Origin = @{})
        & (Get-Module SPListImport) {
            param($S, $F, $M, $O)
            Invoke-ImportColumnMapping -SourceField $S -Field $F -Manual $M -ManualOrigin $O
        } $Source $Field $Manual $Origin
    }

    function Get-Row($Result, [string] $Source) { $Result.Rows | Where-Object SourceField -EQ $Source }
}

Describe 'Name normalization' {
    It 'normalizes <Name> to <Expected>' -ForEach @(
        @{ Name = 'Project_x0020_Lead'; Expected = 'projectlead' }
        @{ Name = 'project lead'; Expected = 'projectlead' }
        @{ Name = 'Fällig am'; Expected = 'falligam' }
        @{ Name = 'Faellig am'; Expected = 'faelligam' }
        @{ Name = 'due_date'; Expected = 'duedate' }
        @{ Name = 'Due Date'; Expected = 'duedate' }
        @{ Name = 'Straße'; Expected = 'strasse' }
        @{ Name = 'STRAẞE'; Expected = 'strasse' }
        @{ Name = 'Café'; Expected = 'cafe' }
        @{ Name = 'ID'; Expected = 'id' }
        @{ Name = 'Owner-ID'; Expected = 'ownerid' }
        @{ Name = '--- / ---'; Expected = '' }
        @{ Name = ''; Expected = '' }
    ) {
        InModuleScope SPListImport -Parameters @{ N = $Name } { ConvertTo-ImportNormalizedName $N } | Should -BeExactly $Expected
    }
}

Describe 'Automatic matching' {
    It 'prefers the internal name over a display name' {
        $result = Invoke-Mapping -Source 'DueDate' -Field @(
            New-Descriptor -InternalName 'DueDate' -DisplayName 'Deadline'
            New-Descriptor -InternalName 'Other' -DisplayName 'DueDate'
        )
        (Get-Row $result 'DueDate').TargetInternalName | Should -Be 'DueDate'
        (Get-Row $result 'DueDate').Origin | Should -Be 'internal name'
    }

    It 'matches by display name' {
        $result = Invoke-Mapping -Source 'Due Date' -Field @(New-Descriptor -InternalName 'DueDate' -DisplayName 'Due Date')
        (Get-Row $result 'Due Date').TargetInternalName | Should -Be 'DueDate'
        (Get-Row $result 'Due Date').Origin | Should -Be 'display name'
    }

    It 'matches by normalized name' {
        $result = Invoke-Mapping -Source 'due_date' -Field @(New-Descriptor -InternalName 'Deadline1' -DisplayName 'Due Date')
        (Get-Row $result 'due_date').TargetInternalName | Should -Be 'Deadline1'
        (Get-Row $result 'due_date').Origin | Should -Be 'normalized name'
    }

    It 'matches an escaped internal name by normalized name' {
        $result = Invoke-Mapping -Source 'project lead' -Field @(New-Descriptor -InternalName 'Project_x0020_Lead' -DisplayName 'Lead')
        (Get-Row $result 'project lead').TargetInternalName | Should -Be 'Project_x0020_Lead'
    }

    It 'ignores case in exact stages' {
        $result = Invoke-Mapping -Source 'dueDATE' -Field @(New-Descriptor -InternalName 'DueDate')
        (Get-Row $result 'dueDATE').Origin | Should -Be 'internal name'
    }

    It 'does not match Fällig am with Faellig am' {
        $result = Invoke-Mapping -Source 'Fällig am' -Field @(New-Descriptor -InternalName 'Faellig' -DisplayName 'Faellig am')
        (Get-Row $result 'Fällig am').TargetInternalName | Should -BeNullOrEmpty
        $result.Issues.Code | Should -Contain 'unmapped-source-field'
    }

    It 'only considers writable, supported fields, so Created is not ambiguous' {
        $result = Invoke-Mapping -Source 'Created' -Field @(
            New-Descriptor -InternalName 'Created' -Type 'DateTime' -Writable $false -ExclusionReason 'read-only'
            New-Descriptor -InternalName 'CreatedOn' -DisplayName 'Created' -Type 'DateTime'
        )
        (Get-Row $result 'Created').TargetInternalName | Should -Be 'CreatedOn'
        (Get-Row $result 'Created').Origin | Should -Be 'display name'
    }

    It 'explains an unmapped source whose name belongs to a non-writable field' {
        $result = Invoke-Mapping -Source 'ID' -Field @(New-Descriptor -InternalName 'ID' -Type 'Counter' -Writable $false -ExclusionReason 'read-only')
        $issue = $result.Issues | Where-Object Code -EQ 'unmapped-source-field'
        $issue.Severity | Should -Be 'Warning'
        $issue.Message | Should -BeLike "*a non-writable target with this name exists: 'ID' (not writable: read-only)*"
    }
}

Describe 'Ambiguity and conflicts' {
    It 'leaves a source with two candidates unmapped and lists both' {
        $result = Invoke-Mapping -Source 'Owner' -Field @(
            New-Descriptor -InternalName 'Owner1' -DisplayName 'Owner' -Type 'User'
            New-Descriptor -InternalName 'Owner2' -DisplayName 'Owner' -Type 'User'
        )
        (Get-Row $result 'Owner').TargetInternalName | Should -BeNullOrEmpty
        (Get-Row $result 'Owner').Origin | Should -Be 'ambiguous'
        $issue = $result.Issues | Where-Object Code -EQ 'mapping-ambiguous'
        $issue.SourceField | Should -Be 'Owner'
        $issue.Message | Should -BeLike "*Owner1 ('Owner'), Owner2 ('Owner')*"
        @($result.Issues | Where-Object Code -EQ 'unmapped-source-field').Count | Should -Be 0
    }

    It 'maps neither of two sources that claim one target, and names both' {
        $result = Invoke-Mapping -Source 'Due Date', 'due-date' -Field @(New-Descriptor -InternalName 'DueDate' -DisplayName 'Due Date')
        (Get-Row $result 'Due Date').TargetInternalName | Should -BeNullOrEmpty
        (Get-Row $result 'due-date').TargetInternalName | Should -BeNullOrEmpty
        (Get-Row $result 'Due Date').Origin | Should -Be 'conflict'
        $issue = $result.Issues | Where-Object Code -EQ 'mapping-conflict'
        $issue.TargetField | Should -Be 'DueDate'
        $issue.Message | Should -BeLike "*'Due Date' and 'due-date'*DueDate*"
        $result.HasErrors | Should -BeFalse
    }
}

Describe 'Manual mappings' {
    BeforeAll {
        $script:fields = @(
            New-Descriptor -InternalName 'Title' -Required
            New-Descriptor -InternalName 'Status' -Type 'Choice'
            New-Descriptor -InternalName 'ProjectStatus' -DisplayName 'Project Status' -Type 'Choice'
            New-Descriptor -InternalName 'ProjectLead' -DisplayName 'Project Lead' -Type 'User'
            New-Descriptor -InternalName 'Owner' -Type 'User'
            New-Descriptor -InternalName 'Created' -Type 'DateTime' -Writable $false -ExclusionReason 'read-only'
            New-Descriptor -InternalName 'Site' -Type 'Location' -Supported $false
        )
    }

    It 'overrides an automatic match' {
        $result = Invoke-Mapping -Source 'Title', 'Status' -Field $fields -Manual @{ Status = 'ProjectStatus' } -Origin @{ Status = 'profile' }
        (Get-Row $result 'Status').TargetInternalName | Should -Be 'ProjectStatus'
        (Get-Row $result 'Status').Origin | Should -Be 'profile'
    }

    It 'ignores a source mapped to null and shows it as ignored' {
        $result = Invoke-Mapping -Source 'Title', 'Internal Notes' -Field $fields -Manual @{ 'Internal Notes' = $null } -Origin @{ 'Internal Notes' = 'profile' }
        (Get-Row $result 'Internal Notes').Origin | Should -Be 'ignored'
        (Get-Row $result 'Internal Notes').TargetInternalName | Should -BeNullOrEmpty
        @($result.Issues | Where-Object SourceField -EQ 'Internal Notes').Count | Should -Be 0
    }

    It 'takes the parameter mapping over the profile mapping (through the options)' {
        $options = InModuleScope SPListImport {
            Get-ImportOption -ImportProfile @{ schemaVersion = 1; mapping = @{ Lead = 'Owner' } } -BoundParameters @{ Mapping = @{ Lead = 'ProjectLead' } }
        }
        $result = Invoke-Mapping -Source 'Title', 'Lead' -Field $fields -Manual $options.mapping -Origin $options.run.mappingOrigin
        (Get-Row $result 'Lead').TargetInternalName | Should -Be 'ProjectLead'
        (Get-Row $result 'Lead').Origin | Should -Be 'parameter'
    }

    It 'matches a manual source key and target internal name ignoring case' {
        $result = Invoke-Mapping -Source 'Title', 'Lead' -Field $fields -Manual @{ lead = 'projectlead' }
        (Get-Row $result 'Lead').TargetInternalName | Should -Be 'ProjectLead'
    }

    It 'rejects a display name as target and suggests the internal name' {
        $result = Invoke-Mapping -Source 'Title', 'Lead' -Field $fields -Manual @{ Lead = 'Project Lead' }
        $issue = $result.Issues | Where-Object Code -EQ 'mapping-target-display-name'
        $issue.Severity | Should -Be 'Error'
        $issue.Message | Should -BeLike "*'Lead'*'Project Lead'*display name*use 'ProjectLead'*"
        $result.HasRunErrors | Should -BeTrue
    }

    It 'rejects <Code>' -ForEach @(
        @{ Target = 'NoSuchField'; Code = 'mapping-target-not-found'; Message = "*'Created On'*'NoSuchField'*no field with that internal name*" }
        @{ Target = 'Created'; Code = 'mapping-target-not-writable'; Message = "*'Created'*not writable (read-only)*" }
        @{ Target = 'Site'; Code = 'mapping-target-unsupported'; Message = "*'Site'*Location is not supported*" }
    ) {
        $result = Invoke-Mapping -Source 'Title', 'Created On' -Field $fields -Manual @{ 'Created On' = $Target }
        $issue = $result.Issues | Where-Object Code -EQ $Code
        $issue.Severity | Should -Be 'Error'
        $issue.Message | Should -BeLike $Message
        $result.HasErrors | Should -BeTrue
        $result.HasRunErrors | Should -BeTrue
    }

    It 'stops when a manual mapping and an automatic match use the same target, naming both sources' {
        $result = Invoke-Mapping -Source 'Title', 'Name' -Field $fields -Manual @{ Name = 'Title' }
        $issue = $result.Issues | Where-Object Code -EQ 'mapping-duplicate-target'
        $issue.Message | Should -BeLike "*'Title' and 'Name'*'Title'*"
        $result.HasRunErrors | Should -BeTrue
    }

    It 'stops when two manual mappings use the same target' {
        $result = Invoke-Mapping -Source 'Title', 'A', 'B' -Field $fields -Manual ([ordered]@{ A = 'Owner'; B = 'Owner' })
        ($result.Issues | Where-Object Code -EQ 'mapping-duplicate-target').TargetField | Should -Be 'Owner'
    }

    It 'warns about a mapped source field that the source does not have, and continues' {
        $result = Invoke-Mapping -Source 'Title' -Field $fields -Manual @{ Budget = 'Owner' }
        $issue = $result.Issues | Where-Object Code -EQ 'mapping-source-missing'
        $issue.Severity | Should -Be 'Warning'
        $issue.Message | Should -BeLike "*'Budget'*not in the source*"
        $result.HasErrors | Should -BeFalse
    }
}

Describe 'Coverage' {
    It 'reports a required field without a source and without a default as an error' {
        $result = Invoke-Mapping -Source 'Comment' -Field @(New-Descriptor -InternalName 'Title' -Required)
        $issue = $result.Issues | Where-Object Code -EQ 'required-field-unmapped'
        $issue.Severity | Should -Be 'Error'
        $issue.TargetField | Should -Be 'Title'
        $result.HasErrors | Should -BeTrue
        $result.HasRunErrors | Should -BeFalse
    }

    It 'reports a required field with a default as a warning' {
        $result = Invoke-Mapping -Source 'Comment' -Field @(New-Descriptor -InternalName 'Status' -Type 'Choice' -Required -DefaultValue 'Open')
        ($result.Issues | Where-Object Code -EQ 'required-field-unmapped').Severity | Should -Be 'Warning'
        $result.HasErrors | Should -BeFalse
    }

    It 'reports an unmapped extra column as a warning and maps the others' {
        $result = Invoke-Mapping -Source 'Title', 'Comment' -Field @(New-Descriptor -InternalName 'Title' -Required)
        ($result.Issues | Where-Object Code -EQ 'unmapped-source-field').SourceField | Should -Be 'Comment'
        (Get-Row $result 'Title').TargetInternalName | Should -Be 'Title'
        $result.HasErrors | Should -BeFalse
    }

    It 'lists writable targets without a source as unmapped rows, not as issues' {
        $result = Invoke-Mapping -Source 'Title' -Field @((New-Descriptor -InternalName 'Title'), (New-Descriptor -InternalName 'Notes' -Type 'Note'))
        $row = $result.Rows | Where-Object { -not $_.SourceField }
        $row.TargetInternalName | Should -Be 'Notes'
        $row.Origin | Should -Be 'unmapped'
        @($result.Issues).Count | Should -Be 0
    }
}

Describe 'Mapping table' {
    It 'lists rows in source order with origin labels' {
        $fields = @(
            New-Descriptor -InternalName 'Title' -Required
            New-Descriptor -InternalName 'DueDate' -DisplayName 'Due Date' -Type 'DateTime'
            New-Descriptor -InternalName 'ProjectStatus' -DisplayName 'Project Status' -Type 'Choice'
            New-Descriptor -InternalName 'Notes' -Type 'Note'
        )
        $result = Invoke-Mapping -Source 'Due Date', 'Title', 'State', 'Internal', 'Extra' -Field $fields `
            -Manual ([ordered]@{ State = 'ProjectStatus'; Internal = $null }) -Origin @{ State = 'profile'; Internal = 'parameter' }

        @($result.Rows.SourceField) | Should -Be @('Due Date', 'Title', 'State', 'Internal', 'Extra', $null)
        @($result.Rows.Origin) | Should -Be @('display name', 'internal name', 'profile', 'ignored', 'unmapped', 'unmapped')
        $result.Rows[0].TargetDisplayName | Should -Be 'Due Date'
        $result.Rows[0].TargetType | Should -Be 'DateTime'

        $lines = @(InModuleScope SPListImport -Parameters @{ M = $result } { Format-ImportMappingTable -Mapping $M })
        $lines[0] | Should -Be 'Column mapping: 3 of 5 source field(s) mapped.'
        ($lines -join "`n") | Should -BeLike '*Source field*Target*Internal name*Type*Decided by*'
        $lines | Where-Object { $_ -like 'Due Date*' } | Should -BeLike '*DueDate*DateTime*display name*'
        $lines | Where-Object { $_ -like 'State *' } | Should -BeLike '*ProjectStatus*profile*'
    }

    It 'marks normalized matches for review' {
        $result = Invoke-Mapping -Source 'due_date' -Field @(New-Descriptor -InternalName 'DueDate' -DisplayName 'Due Date')
        $lines = @(InModuleScope SPListImport -Parameters @{ M = $result } { Format-ImportMappingTable -Mapping $M })
        ($lines -join "`n") | Should -BeLike '*normalized name (check)*'
    }
}

Describe 'Determinism' {
    It 'gives the same rows and issues for any order of the field descriptors' {
        $fields = @(
            New-Descriptor -InternalName 'Title' -Required
            New-Descriptor -InternalName 'Owner1' -DisplayName 'Owner' -Type 'User'
            New-Descriptor -InternalName 'Owner2' -DisplayName 'Owner' -Type 'User'
            New-Descriptor -InternalName 'DueDate' -DisplayName 'Due Date' -Type 'DateTime'
            New-Descriptor -InternalName 'Budget' -Type 'Currency' -Required
            New-Descriptor -InternalName 'Notes' -Type 'Note'
            New-Descriptor -InternalName 'Area' -Type 'Choice' -Required -DefaultValue 'North'
            New-Descriptor -InternalName 'Created' -Type 'DateTime' -Writable $false
        )
        $source = 'Title', 'Owner', 'Due Date', 'due-date', 'Comment', 'Created', 'Lead'
        $manual = [ordered]@{ Lead = 'Notes'; Missing = 'Budget' }
        $reference = Invoke-Mapping -Source $source -Field $fields -Manual $manual | ConvertTo-Json -Depth 4

        foreach ($seed in 1..5) {
            $shuffled = $fields | Get-Random -Count $fields.Count -SetSeed $seed
            Invoke-Mapping -Source $source -Field $shuffled -Manual $manual | ConvertTo-Json -Depth 4 | Should -Be $reference
        }
    }
}

Describe 'Mapping stage' {
    BeforeAll {
        $script:siteUrl = 'https://contoso.sharepoint.com/sites/projects'
        function New-MappingContext([hashtable] $Bound = @{}, [hashtable] $Profile) {
            $bound = @{ SiteUrl = $script:siteUrl; List = 'Projects' } + $Bound
            $options = & (Get-Module SPListImport) { param($B, $P) Get-ImportOption -BoundParameters $B -ImportProfile $P } $bound $Profile
            @{
                Options = $options; SourceFields = @('Title', 'Lead', 'Comment'); Records = [System.Collections.Generic.List[object]]::new()
                Schema = [pscustomobject]@{ Fields = @(
                        New-Descriptor -InternalName 'Title' -Required
                        New-Descriptor -InternalName 'ProjectLead' -DisplayName 'Project Lead' -Type 'User'
                        New-Descriptor -InternalName 'Budget' -Type 'Currency' -Required
                    )
                }
                Mapping = $null
            }
        }
        function Invoke-Stage($Context) { & (Get-Module SPListImport) { param($C) Invoke-ImportMapping -Context $C } $Context }
    }

    It 'shows the table and the issues in a dry run, and continues despite a required-field error' {
        $context = New-MappingContext @{ Mapping = @{ Lead = 'ProjectLead' } }
        $output = @(Invoke-Stage $context 6>&1 3>&1)
        $information = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$($_.MessageData)" })
        $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message)

        $information[0] | Should -Be 'Column mapping: 2 of 3 source field(s) mapped.'
        $warnings | Should -Contain "The source field 'Comment' matches no writable field and is not imported."
        ($warnings | Where-Object { $_ -like 'Mapping error: *Budget*' }) | Should -Not -BeNullOrEmpty
        $context.Mapping.HasErrors | Should -BeTrue
    }

    It 'stops a real import with a required-field error before writing' {
        $context = New-MappingContext @{ Mapping = @{ Lead = 'ProjectLead' }; Execute = [switch] $true }
        { Invoke-Stage $context 3>$null } | Should -Throw -ErrorId 'SPListImport.MappingIncomplete' -ExpectedMessage '*Budget*'
    }

    It 'stops every run on an invalid manual mapping, with every error in the message' {
        $context = New-MappingContext @{ Mapping = @{ Lead = 'Project Lead'; Comment = 'Nope' } }
        { Invoke-Stage $context 3>$null 6>$null } | Should -Throw -ErrorId 'SPListImport.MappingInvalid' -ExpectedMessage "*use 'ProjectLead'*'Nope'*"
    }

    It 'never converts a record when the mapping is invalid' {
        Register-PnPMock -CurrentConnection (New-PnPMockConnection -Url $siteUrl) -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
        )
        Mock -ModuleName SPListImport ConvertTo-ImportValue { throw 'must not run' }
        InModuleScope SPListImport { Register-ImportValueConverter -Type 'Text' -Converter { param($Value) $Value } }
        try {
            $source = Join-Path $TestDrive 'projects.csv'
            "Title,Lead`nA,B" | Set-Content $source
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Mapping @{ Lead = 'NoSuchField' } 3>$null 6>$null } |
                Should -Throw -ErrorId 'SPListImport.MappingInvalid,Import-SPListData'
            Should -Invoke -ModuleName SPListImport ConvertTo-ImportValue -Times 0 -Exactly
        } finally {
            InModuleScope SPListImport { Unregister-ImportValueConverter -Type 'Text' }
        }
    }
}
