# Unit tests for the field resolvers (field-resolvers): users, lookups and
# managed metadata, resolved through the converter registry with every PnP
# cmdlet mocked. Fictional data only (contoso.example.com).

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    $script:domain = 'contoso.example.com'
    $script:lookupListId = [guid] 'b6f3c1d2-4e5f-4a6b-8c7d-9e0f1a2b3c4d'
    $script:termSetId = '5c1a2b3d-1111-4a6b-8c7d-000000000001'
    $script:termStoreId = '5c1a2b3d-2222-4a6b-8c7d-000000000002'

    function New-Field {
        param([string] $Type, [hashtable] $Property = @{})
        $field = @{ InternalName = "My$Type"; DisplayName = "My $Type"; Type = $Type; AllowMultipleValues = $Type -like '*Multi' }
        foreach ($key in $Property.Keys) { $field[$key] = $Property[$key] }
        [pscustomobject] $field
    }

    function New-Settings {
        param([hashtable] $LookupKeyFields = @{}, [switch] $DisplayNames, [switch] $Export)
        & (Get-Module SPListImport) {
            param($K, $D, $E) New-ImportConversionSetting -Culture 'de-DE' -LookupKeyFields $K -ResolveUserDisplayNames $D -SharePointExportValues $E
        } $LookupKeyFields ([bool] $DisplayNames) ([bool] $Export)
    }

    function Convert-Value {
        param([AllowNull()] $Value, $Field, $Settings = (New-Settings))
        & (Get-Module SPListImport) { param($V, $F, $S) ConvertTo-ImportFieldValue -Value $V -Field $F -Settings $S } $Value $Field $Settings
    }

    function Get-Code($Result) { @($Result.Issues | ForEach-Object Code) }

    function New-User([int] $Id, [string] $Account, [string] $Email = $Account) {
        [pscustomobject]@{ Id = $Id; LoginName = "i:0#.f|membership|$Account"; Email = $Email; Title = "User $Id" }
    }

    function New-Term {
        param([string] $Name, [string] $Id, [string[]] $Labels = @(), [object[]] $Children = @(), [switch] $Deprecated, [switch] $NotAvailable)
        [pscustomobject]@{
            Name                  = $Name
            Id                    = [guid] $Id
            Labels                = @(@($Name) + $Labels | ForEach-Object { [pscustomobject]@{ Value = $_ } })
            IsDeprecated          = [bool] $Deprecated
            IsAvailableForTagging = -not $NotAvailable
            Terms                 = $Children
        }
    }

    function New-LookupItem([int] $Id, [hashtable] $Values) {
        $fieldValues = @{ ID = $Id }
        foreach ($key in $Values.Keys) { $fieldValues[$key] = $Values[$key] }
        [pscustomobject]@{ Id = $Id; FieldValues = $fieldValues }
    }

    # Users of the site, the people picker's directory, site groups.
    $script:SiteUsers = @(
        New-User 11 "adele.vance@$domain"
        New-User 12 "alex.wilber@$domain"
        New-User 13 "twin.one@$domain" "shared@$domain"
        New-User 14 "twin.two@$domain" "shared@$domain"
    )
    $script:Directory = @{
        "megan.bowen@$domain" = @{ IsResolved = $true; Key = "i:0#.f|membership|megan.bowen@$domain" }
        "lynne@$domain"       = @{ IsResolved = $false; MultipleMatches = @(
                @{ Key = "i:0#.f|membership|lynne@$domain"; EntityData = @{ Email = "lynne@$domain" } }
                @{ Key = "i:0#.f|membership|lynne_guest#ext#@$domain"; EntityData = @{ Email = "lynne@$domain" } }) }
    }
    $script:SiteGroups = @(
        [pscustomobject]@{ Id = 5; Title = 'Project Owners' }
        [pscustomobject]@{ Id = 6; Title = 'Project Members' }
    )
    $script:GroupMembers = @{ 6 = @($SiteUsers[0]) }

    # Lookup list "Projects" (the target of Lookup fields).
    $script:LookupFields = @{
        Title       = [pscustomobject]@{ InternalName = 'Title'; TypeAsString = 'Text'; Indexed = $false }
        ProjectCode = [pscustomobject]@{ InternalName = 'ProjectCode'; TypeAsString = 'Text'; Indexed = $true }
        Budget      = [pscustomobject]@{ InternalName = 'Budget'; TypeAsString = 'Number'; Indexed = $false }
        ID          = [pscustomobject]@{ InternalName = 'ID'; TypeAsString = 'Counter'; Indexed = $false }
        Notes       = [pscustomobject]@{ InternalName = 'Notes'; TypeAsString = 'Note'; Indexed = $false }
    }
    $script:LookupItems = @(
        New-LookupItem 1 @{ Title = 'Alpha'; ProjectCode = 'P-0041'; Budget = 1000.0 }
        New-LookupItem 2 @{ Title = 'alpha '; ProjectCode = 'P-0042'; Budget = 1250.5 }
        New-LookupItem 3 @{ Title = 'Beta'; ProjectCode = 'P-0043'; Budget = 1500.0 }
        New-LookupItem 4 @{ Title = 'Gamma'; ProjectCode = 'P-0044'; Budget = 2000.0 }
    )

    # Term set "Locations".
    $script:TermTree = @(
        New-Term 'Europe' '00000000-0000-0000-0000-0000000000e1' -Children @(
            New-Term 'Germany' '00000000-0000-0000-0000-0000000000d1' -Labels 'Deutschland' -Children @(
                New-Term 'Berlin' '00000000-0000-0000-0000-0000000000b1'
                New-Term 'Bonn' '00000000-0000-0000-0000-0000000000b2' -Deprecated
                New-Term 'Hamburg' '00000000-0000-0000-0000-0000000000b3' -NotAvailable
            )
            New-Term "R$([char] 0xFF06)D" '00000000-0000-0000-0000-0000000000f1'
        )
        New-Term 'USA' '00000000-0000-0000-0000-0000000000a1' -Children @(
            New-Term 'New Hampshire' '00000000-0000-0000-0000-0000000000a2' -Children @(
                New-Term 'Berlin' '00000000-0000-0000-0000-0000000000a3'
            )
        )
        New-Term 'Asia' '00000000-0000-0000-0000-0000000000c1' -Children @(
            New-Term 'Japan' '00000000-0000-0000-0000-0000000000c2'
        )
    )

    function Register-ResolverMock {
        # Mocks every PnP cmdlet the resolvers read with, and the write
        # cmdlets they must never call. Called from each BeforeEach.
        $script:LookupItemCount = 4
        $script:PickerQueries = [System.Collections.Generic.List[string]]::new()
        $script:PickerTypes = [System.Collections.Generic.List[int]]::new()

        Mock -ModuleName SPListImport Get-PnPUser { $script:SiteUsers }
        Mock -ModuleName SPListImport Get-PnPGroup { $script:SiteGroups }
        Mock -ModuleName SPListImport Get-PnPGroupMember { $script:GroupMembers[[int] "$($Group.Id)"] }
        Mock -ModuleName SPListImport Invoke-PnPSPRestMethod {
            $query = $Content.queryParams.QueryString
            $script:PickerQueries.Add($query)
            $script:PickerTypes.Add([int] $Content.queryParams.PrincipalType)
            $entity = $script:Directory[$query]
            if (-not $entity) {
                # Unknown: the picker only suggests similar principals.
                $entity = @{ IsResolved = $false; MultipleMatches = @(@{ Key = "i:0#.f|membership|someone.else@$domain"; EntityData = @{ Email = "someone.else@$domain" } }) }
            }
            [pscustomobject]@{ value = ($entity | ConvertTo-Json -Depth 5) }
        }
        Mock -ModuleName SPListImport New-PnPUser { [pscustomobject]@{ Id = 100 + $script:PickerQueries.Count; LoginName = $LoginName } }

        Mock -ModuleName SPListImport Get-PnPList { [pscustomobject]@{ Id = $script:lookupListId; Title = 'Projects'; ItemCount = $script:LookupItemCount } }
        Mock -ModuleName SPListImport Get-PnPField { $script:LookupFields[$Identity.Name] }
        Mock -ModuleName SPListImport Get-PnPListItem {
            if (-not $Query) { return $script:LookupItems }
            $wanted = @([regex]::Matches($Query, "<Value Type='[^']+'>([^<]*)</Value>") | ForEach-Object { $_.Groups[1].Value })
            $key = [regex]::Match($Query, "<In><FieldRef Name='([^']+)'/>").Groups[1].Value
            $script:LookupItems | Where-Object { "$($_.FieldValues[$key])".Trim() -in $wanted }
        }

        Mock -ModuleName SPListImport Get-PnPTermGroup {
            [pscustomobject]@{ Id = [guid] '5c1a2b3d-3333-4a6b-8c7d-000000000003'; Name = 'Site'; TermSets = @([pscustomobject]@{ Id = [guid] '5c1a2b3d-9999-4a6b-8c7d-000000000009' }) }
            [pscustomobject]@{ Id = [guid] '5c1a2b3d-4444-4a6b-8c7d-000000000004'; Name = 'Corporate'; TermSets = @([pscustomobject]@{ Id = [guid] $script:termSetId }) }
        }
        Mock -ModuleName SPListImport Get-PnPTermSet {
            switch ("$($TermGroup.Id)") {
                '5c1a2b3d-3333-4a6b-8c7d-000000000003' { [pscustomobject]@{ Id = [guid] '5c1a2b3d-9999-4a6b-8c7d-000000000009' } }
                '5c1a2b3d-4444-4a6b-8c7d-000000000004' { [pscustomobject]@{ Id = [guid] $script:termSetId } }
            }
        }
        # Term tree by term set ID (CSOM, wrapped): the known term set's tree.
        Mock -ModuleName SPListImport Read-ImportTermSetTree {
            if ($Field.TermSetId -eq $script:termSetId) { [pscustomobject]@{ Found = $true; Terms = $script:TermTree } }
            else { [pscustomobject]@{ Found = $false; Terms = @() } }
        }
        # Direct lookup by term set ID (CSOM, wrapped): finds the known term set.
        Mock -ModuleName SPListImport Get-ImportTermSetGroupId {
            if ($Field.TermSetId -eq $script:termSetId) { [guid] '5c1a2b3d-4444-4a6b-8c7d-000000000004' }
        }
        Mock -ModuleName SPListImport Get-PnPTerm { $script:TermTree }

        # Write cmdlets resolvers must never call.
        foreach ($command in 'New-PnPTerm', 'New-PnPTermSet', 'New-PnPGroup', 'Add-PnPGroupMember', 'Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'Remove-PnPUser') {
            Mock -ModuleName SPListImport $command {}
        }
    }
}

Describe 'Resolver registration' {
    BeforeEach { Register-ResolverMock }

    It 'registers <Type> with resolver <Resolver>, needing a connection' -ForEach @(
        @{ Type = 'User'; Resolver = 'Resolve-ImportUserValue' }
        @{ Type = 'UserMulti'; Resolver = 'Resolve-ImportUserValue' }
        @{ Type = 'Lookup'; Resolver = 'Resolve-ImportLookupValue' }
        @{ Type = 'LookupMulti'; Resolver = 'Resolve-ImportLookupValue' }
        @{ Type = 'TaxonomyFieldType'; Resolver = 'Resolve-ImportTaxonomyValue' }
        @{ Type = 'TaxonomyFieldTypeMulti'; Resolver = 'Resolve-ImportTaxonomyValue' }
    ) {
        $entry = InModuleScope SPListImport -Parameters @{ T = $Type } { Get-ImportValueConverter -Type $T }
        $entry.Converter | Should -Be 'ConvertTo-ImportResolvedFieldValue'
        $entry.Resolver | Should -Be $Resolver
        $entry.RequiresConnection | Should -BeTrue
        InModuleScope SPListImport -Parameters @{ C = $Resolver } { Get-Command $C -ErrorAction Stop } | Should -Not -BeNullOrEmpty
    }
}

Describe 'Resolver cache and two-phase resolution' {
    BeforeEach { Register-ResolverMock }

    BeforeAll {
        function New-Record([int] $Row, [System.Collections.Specialized.OrderedDictionary] $Fields) {
            & (Get-Module SPListImport) { param($R, $F) New-SourceRecord -Source 'tasks.csv' -Display "tasks.csv, row $R" -Fields $F } $Row $Fields
        }
        function Invoke-Stage {
            param([object[]] $Records, [object[]] $Fields, [object[]] $Rows, [hashtable] $Bound = @{})
            $options = & (Get-Module SPListImport) {
                param($O) Get-ImportOption -BoundParameters (@{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Tasks' } + $O)
            } $Bound
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($record in $Records) { $list.Add($record) }
            $context = @{
                Options = $options; Records = $list; Connection = $null
                Mapping = [pscustomobject]@{ Rows = $Rows }
                Schema  = [pscustomobject]@{ Fields = $Fields; TimeZone = [pscustomobject]@{ TimeZoneInfo = [TimeZoneInfo]::FindSystemTimeZoneById('Europe/Berlin') } }
            }
            & (Get-Module SPListImport) { param($C) ConvertTo-ImportValue -Context $C } $context 6>$null
            $context
        }
        $script:projectField = New-Field Lookup @{ InternalName = 'Project'; LookupList = $lookupListId.ToString(); LookupField = 'Title' }
        $script:ownerField = New-Field User @{ InternalName = 'Owner'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
        $script:rows = @(
            [pscustomobject]@{ SourceField = 'Project'; TargetInternalName = 'Project'; TargetType = 'Lookup' }
            [pscustomobject]@{ SourceField = 'Owner'; TargetInternalName = 'Owner'; TargetType = 'User' }
        )
    }

    It 'queries SharePoint once for 500 records with one distinct lookup value' {
        $records = foreach ($row in 1..500) { New-Record $row ([ordered]@{ Project = 'P-0042'; Owner = $null }) }
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows -Bound @{ LookupKeyFields = @{ Project = 'ProjectCode' } }

        Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 1 -Exactly
        Should -Invoke -ModuleName SPListImport Get-PnPList -Times 1 -Exactly
        @($context.Records | Where-Object { $_.Values['Project'] -eq 2 }).Count | Should -Be 500
    }

    It 'caches misses too: 500 records with one unknown user ask the people picker once' {
        $records = foreach ($row in 1..500) { New-Record $row ([ordered]@{ Project = $null; Owner = "nobody@$domain" }) }
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows

        Should -Invoke -ModuleName SPListImport Invoke-PnPSPRestMethod -Times 1 -Exactly
        Should -Invoke -ModuleName SPListImport Get-PnPUser -Times 1 -Exactly
        @($context.Records | Where-Object { $_.Issues.Code -contains 'user-not-found' }).Count | Should -Be 500
    }

    It 'resolves in the dry run, before any write, and makes the record invalid' {
        $records = @(New-Record 1 ([ordered]@{ Project = 'Beta'; Owner = "nobody@$domain" }))
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows

        $record = $context.Records[0]
        $record.Values['Project'] | Should -Be 3
        $record.Values.Contains('Owner') | Should -BeFalse
        @($record.Issues | Where-Object Severity -EQ 'Error').Code | Should -Be 'user-not-found'
        Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
    }

    It 'counts the person values matched by display name and their distinct names' {
        # Site users are titled 'User <Id>'; the picker knows no such names.
        $owners = 'User 11', 'User 11', ' user 11', 'User 12', "adele.vance@$domain", 'Nobody Known'
        $records = for ($i = 0; $i -lt $owners.Count; $i++) { New-Record ($i + 2) ([ordered]@{ Project = $null; Owner = $owners[$i] }) }
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows -Bound @{ ResolveUserDisplayNames = [switch] $true }

        $context.DisplayNameMatches.Values | Should -Be 4
        $context.DisplayNameMatches.DistinctNames | Should -Be 2
        @($context.Records | ForEach-Object { $_.Values['Owner'] }) | Should -Be @(11, 11, 11, 12, 11, $null)
        $script:PickerQueries.Count | Should -Be 3
    }

    It 'counts no display name matches when the option is off' {
        $records = @(New-Record 2 ([ordered]@{ Project = $null; Owner = 'User 11' }))
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows
        $context.DisplayNameMatches.Values | Should -Be 0
        $context.Records[0].Issues.Code | Should -Be 'user-identifier-invalid'
    }

    It 'caches the labels of SharePoint export lookup values: 100 records with Beta;#17 query once' {
        $records = foreach ($row in 1..100) { New-Record $row ([ordered]@{ Project = 'Beta;#17'; Owner = $null }) }
        $context = Invoke-Stage -Records $records -Fields @($projectField, $ownerField) -Rows $rows -Bound @{ SharePointExportValues = [switch] $true }

        Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 1 -Exactly
        @($context.Records | Where-Object { $_.Values['Project'] -eq 3 }).Count | Should -Be 100
        @($context.Records | Where-Object { $_.Issues.Count -gt 0 }).Count | Should -Be 0
    }

    It 'keeps one cache per run' {
        $settings = New-Settings
        $null = Convert-Value "adele.vance@$domain" $ownerField $settings
        $null = Convert-Value "ADELE.VANCE@$domain" $ownerField $settings
        $null = Convert-Value "adele.vance@$domain" $ownerField (New-Settings)
        Should -Invoke -ModuleName SPListImport Get-PnPUser -Times 2 -Exactly
    }
}

Describe 'User resolver' {
    BeforeEach { Register-ResolverMock }

    BeforeAll {
        $script:people = New-Field User @{ InternalName = 'Owner'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
        $script:peopleAndGroups = New-Field User @{ InternalName = 'Contact'; UserSelectionMode = 'PeopleAndGroups'; UserSelectionGroup = 0 }
        $script:restricted = New-Field User @{ InternalName = 'Reviewer'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 6 }
    }

    Context 'identifiers' {
        It 'resolves the <Form> of a site user' -ForEach @(
            @{ Form = 'e-mail address'; Value = 'adele.vance@contoso.example.com' }
            @{ Form = 'e-mail address in other case'; Value = '  Adele.Vance@CONTOSO.example.com ' }
            @{ Form = 'claims login name'; Value = 'i:0#.f|membership|adele.vance@contoso.example.com' }
        ) {
            $result = Convert-Value $Value $people
            $result.Value | Should -Be 11
            $result.Issues | Should -BeNullOrEmpty
        }

        It 'resolves a user principal name that differs from the e-mail address' {
            $script:SiteUsers += New-User 15 "pradeep@$domain" "pradeep.gupta@$domain"
            try {
                (Convert-Value "pradeep@$domain" $people).Value | Should -Be 15
                (Convert-Value "pradeep.gupta@$domain" $people).Value | Should -Be 15
            } finally {
                $script:SiteUsers = $script:SiteUsers[0..3]
            }
        }

        It 'rejects the display name <_>' -ForEach 'Adele Vance', 'Vance, Adele', 'adele' {
            $result = Convert-Value $_ $people
            Get-Code $result | Should -Be 'user-identifier-invalid'
            $result.Issues[0].Message | Should -BeLike '*Display names are not accepted*'
            $result.Issues[0].Value | Should -Be $_
            Should -Invoke -ModuleName SPListImport Invoke-PnPSPRestMethod -Times 0 -Exactly
        }
    }

    Context 'site users and the people picker' {
        It 'gives a directory user who is not in the site the warning user-will-be-added' {
            $result = Convert-Value "megan.bowen@$domain" $people
            Get-Code $result | Should -Be 'user-will-be-added'
            $result.Issues[0].Severity | Should -Be 'Warning'
            $result.Value.PSObject.TypeNames | Should -Contain 'SPListImport.PendingUser'
            $result.Value.LoginName | Should -Be "i:0#.f|membership|megan.bowen@$domain"
            Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly
        }

        It 'asks the people picker only for values that are not site users' {
            $null = Convert-Value "alex.wilber@$domain" $people
            $script:PickerQueries.Count | Should -Be 0
        }

        It 'reports a user that matches nothing as user-not-found, ignoring similar suggestions' {
            $result = Convert-Value "nobody@$domain" $people
            Get-Code $result | Should -Be 'user-not-found'
            $result.Value | Should -BeNullOrEmpty
        }

        It 'reports user-ambiguous for <Case>' -ForEach @(
            @{ Case = 'two site users with the same e-mail'; Value = 'shared@contoso.example.com'; Count = 2 }
            @{ Case = 'two exact people picker matches'; Value = 'lynne@contoso.example.com'; Count = 2 }
        ) {
            $result = Convert-Value $Value $people
            Get-Code $result | Should -Be 'user-ambiguous'
            $result.Issues[0].Message | Should -BeLike "*$Count users*"
        }

        It 'never puts the identifier into the message of <Code>' -ForEach @(
            @{ Code = 'user-not-found'; Value = 'nobody@contoso.example.com' }
            @{ Code = 'user-ambiguous'; Value = 'shared@contoso.example.com' }
            @{ Code = 'user-will-be-added'; Value = 'megan.bowen@contoso.example.com' }
            @{ Code = 'user-identifier-invalid'; Value = 'Adele Vance' }
        ) {
            $result = Convert-Value $Value $people
            $result.Issues[0].Code | Should -Be $Code
            $result.Issues[0].Message | Should -Not -BeLike "*$($Value.Split('@')[0])*"
            $result.Issues[0].Value | Should -Be $Value
        }
    }

    Context 'groups and the selection group' {
        It 'resolves a site group in a field that allows groups' {
            $result = Convert-Value 'Project Owners' $peopleAndGroups
            $result.Value | Should -Be 5
            $result.Issues | Should -BeNullOrEmpty
        }

        It 'rejects a group name in a people-only field' {
            Get-Code (Convert-Value 'Project Owners' $people) | Should -Be 'user-identifier-invalid'
        }

        It 'rejects a display name in a field that allows groups' {
            $result = Convert-Value 'Adele Vance' $peopleAndGroups
            Get-Code $result | Should -Be 'user-identifier-invalid'
            $result.Issues[0].Message | Should -BeLike '*name of a site group*'
        }

        It 'accepts a member of the selection group' {
            (Convert-Value "adele.vance@$domain" $restricted).Value | Should -Be 11
        }

        It 'rejects a user outside the selection group with user-not-in-selection-group' {
            $result = Convert-Value "alex.wilber@$domain" $restricted
            Get-Code $result | Should -Be 'user-not-in-selection-group'
            $result.Value | Should -BeNullOrEmpty
        }

        It 'rejects a user who is not yet in the site from a restricted field' {
            Get-Code (Convert-Value "megan.bowen@$domain" $restricted) | Should -Be 'user-not-in-selection-group'
        }

        It 'reads the selection group members once' {
            $settings = New-Settings
            $null = Convert-Value "adele.vance@$domain" $restricted $settings
            $null = Convert-Value "alex.wilber@$domain" $restricted $settings
            Should -Invoke -ModuleName SPListImport Get-PnPGroupMember -Times 1 -Exactly
        }
    }

    Context 'display names (resolveUserDisplayNames)' {
        BeforeAll {
            function New-NamedUser([int] $Id, [string] $Account, [string] $Title) {
                [pscustomobject]@{ Id = $Id; LoginName = "i:0#.f|membership|$Account@$domain"; Email = "$Account@$domain"; Title = $Title }
            }
            function New-Candidate([string] $Account, [string] $DisplayText) {
                @{ Key = "i:0#.f|membership|$Account@$domain"; DisplayText = $DisplayText; EntityData = @{ Email = "$Account@$domain" } }
            }
            function Resolve-Direct([string[]] $Values, $Field, $Settings) {
                & (Get-Module SPListImport) { param($V, $F, $S) Resolve-ImportUserValue -Values $V -Field $F -Settings $S } $Values $Field $Settings
            }
        }

        BeforeEach {
            $script:NamedUsers = @(
                New-NamedUser 11 'adele.vance' 'Adele Vance'
                New-NamedUser 12 'alex.wilber' 'Alex Wilber'
                New-NamedUser 21 'diego.one' 'Diego Siciliani'
                New-NamedUser 22 'diego.two' 'Diego Siciliani'
                New-NamedUser 23 'nestor.wilke' 'Nestor Wilke'
                # Principals that are no persons never match by display name.
                [pscustomobject]@{ Id = 3; LoginName = 'c:0(.s|true'; Email = $null; Title = 'Everyone' }
                [pscustomobject]@{ Id = 4; LoginName = 'c:0o.c|federateddirectoryclaimprovider|00000000-0000-0000-0000-0000000000aa'; Email = $null; Title = 'Project Team' }
            )
            Mock -ModuleName SPListImport Get-PnPUser { $script:NamedUsers }
            $script:Directory['Adele Vance'] = @{ IsResolved = $true; Key = "i:0#.f|membership|adele.vance@$domain"; DisplayText = 'Adele Vance' }
            $script:Directory['Megan Bowen'] = @{ IsResolved = $true; Key = "i:0#.f|membership|megan.bowen@$domain"; DisplayText = 'Megan Bowen' }
            $script:Directory['Alex Wilber'] = @{ IsResolved = $false; MultipleMatches = @(
                    New-Candidate 'alex.wilber' 'Alex Wilber'
                    New-Candidate 'alex.wilber2' 'Alex Wilber') }
            $script:Directory['Lee Gu'] = @{ IsResolved = $true; Key = "i:0#.f|membership|lee.gustafsson@$domain"; DisplayText = 'Lee Gustafsson' }
            $script:Directory['Isaiah Langer'] = @{ IsResolved = $false; MultipleMatches = @(New-Candidate 'isaiah.smith' 'Isaiah Langer-Smith') }
            $script:named = New-Settings -DisplayNames
        }

        AfterEach {
            foreach ($key in 'Adele Vance', 'Megan Bowen', 'Alex Wilber', 'Lee Gu', 'Isaiah Langer') { $script:Directory.Remove($key) }
        }

        It 'resolves a site user by display name, in any case and with spaces' {
            $result = Convert-Value '  adele VANCE ' $people $named
            $result.Value | Should -Be 11
            $result.Issues | Should -BeNullOrEmpty
        }

        It 'gives a directory user who is not in the site the warning user-will-be-added' {
            $result = Convert-Value 'Megan Bowen' $people $named
            Get-Code $result | Should -Be 'user-will-be-added'
            $result.Value.LoginName | Should -Be "i:0#.f|membership|megan.bowen@$domain"
            Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly
        }

        It 'resolves a site user who is missing from the directory from the site alone' {
            (Convert-Value 'Nestor Wilke' $people $named).Value | Should -Be 23
        }

        It 'reports user-not-found when the picker only offers a similar name (<Case>)' -ForEach @(
            @{ Case = 'resolved prefix'; Value = 'Lee Gu' }
            @{ Case = 'suggestion'; Value = 'Isaiah Langer' }
            @{ Case = 'no suggestion with a display text'; Value = 'Patti Fernandez' }
        ) {
            $result = Convert-Value $Value $people $named
            Get-Code $result | Should -Be 'user-not-found'
            $result.Value | Should -BeNullOrEmpty
        }

        It 'matches persons only, not groups or system principals of the site' {
            Get-Code (Convert-Value 'Project Team' $people $named) | Should -Be 'user-not-found'
            Get-Code (Convert-Value 'Everyone' $people $named) | Should -Be 'user-not-found'
        }

        It 'lets a site group name win in a field that allows groups' {
            $result = Convert-Value 'Project Owners' $peopleAndGroups $named
            $result.Value | Should -Be 5
            $script:PickerQueries.Count | Should -Be 0
        }

        It 'asks the picker for users only, even when the field allows groups' {
            $null = Convert-Value 'Adele Vance' $peopleAndGroups $named
            $script:PickerTypes | Should -Be @(1)
        }

        It 'reports user-ambiguous for <Case>' -ForEach @(
            @{ Case = 'two site users with the same name'; Value = 'Diego Siciliani' }
            @{ Case = 'a site user and a different directory namesake'; Value = 'Alex Wilber' }
        ) {
            $result = Convert-Value $Value $people $named
            Get-Code $result | Should -Be 'user-ambiguous'
            $result.Issues[0].Message | Should -BeLike '*2 users*'
            $result.Value | Should -BeNullOrEmpty
        }

        It 'counts a person found in the site and in the directory once' {
            (Convert-Value 'Adele Vance' $people $named).Value | Should -Be 11
            $script:PickerQueries | Should -Be @('Adele Vance')
        }

        It 'never matches an identifier by display name' {
            $resolution = Resolve-Direct @("megan.bowen@$domain") $people $named
            $resolution.Issue.Code | Should -Be 'user-will-be-added'
            $resolution.MatchedBy | Should -BeNullOrEmpty
            $script:PickerQueries | Should -Be @("megan.bowen@$domain")
        }

        It 'marks resolutions by display name, and only successful ones' {
            $resolutions = @(Resolve-Direct @('Adele Vance', 'Megan Bowen', 'Diego Siciliani', 'Patti Fernandez', "adele.vance@$domain") $people $named)
            @($resolutions | ForEach-Object MatchedBy) | Should -Be @('DisplayName', 'DisplayName', $null, $null, $null)
        }

        It 'applies the selection group to a display name match' {
            (Convert-Value 'Adele Vance' $restricted $named).Value | Should -Be 11
            Get-Code (Convert-Value 'Megan Bowen' $restricted $named) | Should -Be 'user-not-in-selection-group'
        }

        It 'reports the ambiguous item of a UserMulti value with its own issue' {
            $field = New-Field UserMulti @{ InternalName = 'Team'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
            $result = Convert-Value 'Adele Vance; Alex Wilber' $field $named
            Get-Code $result | Should -Be 'user-ambiguous'
            $result.Issues[0].Value | Should -Be 'Alex Wilber'
            $result.Value | Should -BeNullOrEmpty
            (Convert-Value 'Adele Vance; Nestor Wilke' $field $named).Value | Should -Be @(11, 23)
        }

        It 'asks the picker once per distinct name and run' {
            foreach ($value in 'Adele Vance', 'adele vance ', 'Adele Vance', 'Nestor Wilke') { $null = Convert-Value $value $people $named }
            $script:PickerQueries.Count | Should -Be 2
        }

        It 'never puts the name into the message of <Code>' -ForEach @(
            @{ Code = 'user-not-found'; Value = 'Patti Fernandez' }
            @{ Code = 'user-ambiguous'; Value = 'Diego Siciliani' }
            @{ Code = 'user-will-be-added'; Value = 'Megan Bowen' }
        ) {
            $result = Convert-Value $Value $people $named
            $result.Issues[0].Code | Should -Be $Code
            foreach ($part in $Value.Split(' ')) { $result.Issues[0].Message | Should -Not -BeLike "*$part*" }
            $result.Issues[0].Value | Should -Be $Value
        }

        It 'rejects display names when the option is off, naming the option' {
            $result = Convert-Value 'Adele Vance' $people
            Get-Code $result | Should -Be 'user-identifier-invalid'
            $result.Issues[0].Message | Should -BeLike '*resolveUserDisplayNames*'
            $script:PickerQueries.Count | Should -Be 0
        }
    }

    Context 'adding users during a real import' {
        BeforeAll {
            function New-PendingUser([string] $Account) {
                [pscustomobject]@{ PSTypeName = 'SPListImport.PendingUser'; LoginName = "i:0#.f|membership|$Account" }
            }
            function New-EnsureContext([bool] $IsDryRun) {
                $records = [System.Collections.Generic.List[object]]::new()
                foreach ($values in @(
                        [ordered]@{ Title = 'A'; Owner = (New-PendingUser "megan.bowen@$domain"); Team = @(11, (New-PendingUser "megan.bowen@$domain")) }
                        [ordered]@{ Title = 'B'; Owner = (New-PendingUser "megan.bowen@$domain"); Team = @((New-PendingUser "joni.sherman@$domain")) }
                        [ordered]@{ Title = 'C'; Owner = (New-PendingUser "diego.siciliani@$domain") })) {
                    $records.Add([pscustomobject]@{ Values = $values; Status = 'Valid'; Issues = [System.Collections.Generic.List[object]]::new() })
                }
                $records[2].Status = 'Invalid'
                @{ IsDryRun = $IsDryRun; Connection = $null; Records = $records; UserAdditions = [System.Collections.Generic.List[object]]::new() }
            }
            function Complete-Resolution($Context) {
                & (Get-Module SPListImport) { param($C) Complete-ImportUserResolution -Context $C } $Context 6>$null
            }
        }

        It 'adds no user in a dry run' {
            $context = New-EnsureContext -IsDryRun $true
            Complete-Resolution $context
            Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly
            $context.UserAdditions.Count | Should -Be 0
            $context.Records[0].Values['Owner'].LoginName | Should -BeLike '*megan.bowen*'
        }

        It 'adds each distinct user of Valid records once and fills in the IDs' {
            Mock -ModuleName SPListImport New-PnPUser {
                [pscustomobject]@{ Id = if ($LoginName -like '*megan*') { 21 } else { 22 }; LoginName = $LoginName }
            }
            $context = New-EnsureContext -IsDryRun $false
            Complete-Resolution $context

            Should -Invoke -ModuleName SPListImport New-PnPUser -Times 2 -Exactly
            Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly -ParameterFilter { $LoginName -like '*diego*' }
            $context.Records[0].Values['Owner'] | Should -Be 21
            $context.Records[0].Values['Team'] | Should -Be @(11, 21)
            $context.Records[1].Values['Team'] | Should -Be @(22)
            @($context.UserAdditions.Id) | Should -Be @(21, 22)
        }

        It 'marks a record Failed when its user cannot be added' {
            Mock -ModuleName SPListImport New-PnPUser {
                if ($LoginName -like '*joni*') { throw 'The user cannot be found.' }
                [pscustomobject]@{ Id = 21; LoginName = $LoginName }
            }
            $context = New-EnsureContext -IsDryRun $false
            Complete-Resolution $context

            $context.Records[0].Status | Should -Be 'Valid'
            $context.Records[1].Status | Should -Be 'Failed'
            $context.Records[1].Issues[0].Code | Should -Be 'user-ensure-failed'
            $context.Records[1].Issues[0].Message | Should -Not -BeLike '*joni*'
            @($context.UserAdditions.Id) | Should -Be @(21)
        }
    }
}

Describe 'Lookup resolver' {
    BeforeEach { Register-ResolverMock }

    BeforeAll {
        $script:lookup = New-Field Lookup @{ InternalName = 'Project'; LookupList = $lookupListId.ToString(); LookupField = 'Title' }
    }

    Context 'key field' {
        It 'matches the display field by default, trimmed and case-insensitively' {
            (Convert-Value '  beta ' $lookup).Value | Should -Be 3
            (Convert-Value 'GAMMA' $lookup).Value | Should -Be 4
        }

        It 'matches the key field from lookupKeyFields' {
            $result = Convert-Value 'P-0042' $lookup (New-Settings -LookupKeyFields @{ Project = 'ProjectCode' })
            $result.Value | Should -Be 2
            $result.Issues | Should -BeNullOrEmpty
        }

        It 'matches a numeric key field numerically: <Value>' -ForEach @(
            @{ Value = '1500' }, @{ Value = '1.500,00' }, @{ Value = [decimal] 1500 }
        ) {
            (Convert-Value $Value $lookup (New-Settings -LookupKeyFields @{ Project = 'Budget' })).Value | Should -Be 3
        }

        It 'matches the ID key field' {
            (Convert-Value '4' $lookup (New-Settings -LookupKeyFields @{ Project = 'ID' })).Value | Should -Be 4
        }

        It 'reports a value that is not a number for a numeric key field as lookup-not-found' {
            $result = Convert-Value 'lots' $lookup (New-Settings -LookupKeyFields @{ Project = 'Budget' })
            Get-Code $result | Should -Be 'lookup-not-found'
            $result.Issues[0].Message | Should -BeLike '*not a number*'
        }

        It 'stops the run for a key field of type <Case>' -ForEach @(
            @{ Case = 'Note'; Key = 'Notes'; Message = "*'Project'*Notes*type Note*" }
            @{ Case = 'missing'; Key = 'Code'; Message = "*'Project'*Code*does not exist*" }
        ) {
            { Convert-Value 'x' $lookup (New-Settings -LookupKeyFields @{ Project = $Key }) } |
                Should -Throw -ErrorId 'SPListImport.LookupKeyFieldInvalid' -ExpectedMessage $Message
        }

        It 'stops the run when the lookup list is not in the site' {
            Mock -ModuleName SPListImport Get-PnPList { $null }
            { Convert-Value 'x' $lookup } | Should -Throw -ErrorId 'SPListImport.LookupListNotFound'
        }
    }

    Context 'matching' {
        It 'reports lookup-not-found' {
            $result = Convert-Value 'Delta' $lookup
            Get-Code $result | Should -Be 'lookup-not-found'
            $result.Issues[0].Value | Should -Be 'Delta'
        }

        It 'reports lookup-ambiguous with the number of matches' {
            $result = Convert-Value 'Alpha' $lookup
            Get-Code $result | Should -Be 'lookup-ambiguous'
            $result.Issues[0].Message | Should -BeLike '*matches 2 items*'
        }

        It 'loads a small lookup list once, with ID and key only' {
            $settings = New-Settings
            $null = Convert-Value 'Beta' $lookup $settings
            $null = Convert-Value 'Gamma' $lookup $settings
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 1 -Exactly -ParameterFilter {
                -not $Query -and ($Fields -join ',') -eq 'ID,Title'
            }
        }
    }

    Context 'large lookup lists' {
        BeforeEach { $script:LookupItemCount = 12000 }

        It 'queries only the distinct values with CAML <In>' {
            $settings = New-Settings -LookupKeyFields @{ Project = 'ProjectCode' }
            $result = & (Get-Module SPListImport) {
                param($F, $S) Invoke-ImportResolution -Items @('P-0043', 'P-0099', 'p-0043') -Field $F -Settings $S -Resolver 'Resolve-ImportLookupValue'
            } $lookup $settings
            $result[0].Value | Should -Be 3
            $result[2].Value | Should -Be 3
            $result[1].Issue.Code | Should -Be 'lookup-not-found'
            Should -Invoke -ModuleName SPListImport Get-PnPListItem -Times 1 -Exactly -ParameterFilter {
                $Query -like "*<In><FieldRef Name='ProjectCode'/>*" -and $Query -like "*>P-0043<*" -and $Query -like "*>P-0099<*"
            }
        }

        It 'warns once when the key field of a large list is not indexed' {
            $settings = New-Settings
            $warnings = & { $null = Convert-Value 'Beta' $lookup $settings; $null = Convert-Value 'Gamma' $lookup $settings } 3>&1 |
                Where-Object { $_ -is [System.Management.Automation.WarningRecord] }
            @($warnings).Count | Should -Be 1
            "$($warnings[0])" | Should -BeLike "*'Title' is not indexed*"
        }

        It 'does not warn when the key field is indexed' {
            $warnings = & { $null = Convert-Value 'P-0043' $lookup (New-Settings -LookupKeyFields @{ Project = 'ProjectCode' }) } 3>&1 |
                Where-Object { $_ -is [System.Management.Automation.WarningRecord] }
            $warnings | Should -BeNullOrEmpty
        }
    }
}

Describe 'Taxonomy resolver' {
    BeforeEach { Register-ResolverMock }

    BeforeAll {
        $script:taxonomy = New-Field TaxonomyFieldType @{ InternalName = 'Location'; TermSetId = $termSetId; TermStoreId = $termStoreId; AnchorId = $null }
        $script:anchored = New-Field TaxonomyFieldType @{ InternalName = 'Office'; TermSetId = $termSetId; TermStoreId = $termStoreId; AnchorId = '00000000-0000-0000-0000-0000000000e1' }
    }

    Context 'value forms' {
        It 'resolves <Case>' -ForEach @(
            @{ Case = 'the default label'; Value = 'Germany'; Id = '00000000-0000-0000-0000-0000000000d1' }
            @{ Case = 'another label, case-insensitively'; Value = 'deutschland'; Id = '00000000-0000-0000-0000-0000000000d1' }
            @{ Case = 'a path'; Value = 'Europe > Germany'; Id = '00000000-0000-0000-0000-0000000000d1' }
            @{ Case = 'a partial path'; Value = 'Deutschland>Berlin'; Id = '00000000-0000-0000-0000-0000000000b1' }
            @{ Case = 'a full path'; Value = 'Europe > Germany > Berlin'; Id = '00000000-0000-0000-0000-0000000000b1' }
            @{ Case = 'a term GUID'; Value = '{00000000-0000-0000-0000-0000000000C2}'; Id = '00000000-0000-0000-0000-0000000000c2' }
            @{ Case = 'a label stored with a full-width ampersand'; Value = 'R&D'; Id = '00000000-0000-0000-0000-0000000000f1' }
        ) {
            $result = Convert-Value $Value $taxonomy
            $result.Value | Should -Be $Id
            $result.Issues | Should -BeNullOrEmpty
        }

        It 'reports term-not-found for <Case>' -ForEach @(
            @{ Case = 'an unknown label'; Value = 'Atlantis' }
            @{ Case = 'a path that does not exist'; Value = 'Asia > Berlin' }
            @{ Case = 'an unknown GUID'; Value = '00000000-0000-0000-0000-000000000999' }
            @{ Case = 'an empty path segment'; Value = 'Germany >' }
        ) {
            Get-Code (Convert-Value $Value $taxonomy) | Should -Be 'term-not-found'
        }

        It 'only considers terms below the anchor' {
            (Convert-Value 'Germany' $anchored).Value | Should -Be '00000000-0000-0000-0000-0000000000d1'
            Get-Code (Convert-Value 'Japan' $anchored) | Should -Be 'term-not-found'
            # Below the anchor, 'Berlin' is no longer ambiguous.
            (Convert-Value 'Berlin' $anchored).Value | Should -Be '00000000-0000-0000-0000-0000000000b1'
        }

        It 'loads the term tree once per run, by term set ID' {
            $settings = New-Settings
            $null = Convert-Value 'Germany' $taxonomy $settings
            $null = Convert-Value 'Japan' $taxonomy $settings
            Should -Invoke -ModuleName SPListImport Read-ImportTermSetTree -Times 1 -Exactly
            Should -Invoke -ModuleName SPListImport Get-PnPTerm -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Get-PnPTermGroup -Times 0 -Exactly
        }

        It 'stops the run when the term set is not in the term store' {
            $missing = New-Field TaxonomyFieldType @{ InternalName = 'Topic'; TermSetId = '5c1a2b3d-8888-4a6b-8c7d-000000000008'; TermStoreId = $termStoreId; AnchorId = $null }
            { Convert-Value 'x' $missing } | Should -Throw -ErrorId 'SPListImport.TermSetUnavailable'
        }

        It 'falls back to Get-PnPTerm in the term group when the term tree cannot be read' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            (Convert-Value 'Germany' $taxonomy).Value | Should -Be '00000000-0000-0000-0000-0000000000d1'
            Should -Invoke -ModuleName SPListImport Get-PnPTerm -Times 1 -Exactly -ParameterFilter {
                "$($TermGroup.Id)" -eq '5c1a2b3d-4444-4a6b-8c7d-000000000004' -and "$($TermSet.Id)" -eq $termSetId
            }
            Should -Invoke -ModuleName SPListImport Get-PnPTermGroup -Times 0 -Exactly
        }

        It 'searches the term groups when the direct group lookup fails too' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-ImportTermSetGroupId { throw [System.ArgumentOutOfRangeException]::new('index') }
            (Convert-Value 'Germany' $taxonomy).Value | Should -Be '00000000-0000-0000-0000-0000000000d1'
            Should -Invoke -ModuleName SPListImport Get-PnPTerm -Times 1 -Exactly -ParameterFilter { "$($TermGroup.Id)" -eq '5c1a2b3d-4444-4a6b-8c7d-000000000004' }
        }

        It 'skips a term group whose term sets cannot be read' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-ImportTermSetGroupId { $null }
            Mock -ModuleName SPListImport Get-PnPTermSet {
                if ("$($TermGroup.Id)" -eq '5c1a2b3d-3333-4a6b-8c7d-000000000003') { throw [System.ArgumentOutOfRangeException]::new('index') }
                [pscustomobject]@{ Id = [guid] $script:termSetId }
            }
            (Convert-Value 'Germany' $taxonomy).Value | Should -Be '00000000-0000-0000-0000-0000000000d1'
        }

        It 'names every failed step when the terms cannot be read' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-ImportTermSetGroupId { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-PnPTermGroup { throw [System.InvalidOperationException]::new('Groups unavailable.') }
            $err = { Convert-Value 'x' $taxonomy } | Should -Throw -ErrorId 'SPListImport.TermSetUnavailable' -PassThru
            $err.CategoryInfo.Category | Should -Be 'ReadError'
            $err.Exception.Message | Should -BeLike '*reading the term tree by ID failed: ArgumentOutOfRangeException*'
            $err.Exception.Message | Should -BeLike '*direct lookup of the term group failed: ArgumentOutOfRangeException*'
            $err.Exception.Message | Should -BeLike '*listing the term groups failed: InvalidOperationException: Groups unavailable.*'
            $err.Exception.Message | Should -BeLike "*term set $termSetId*-Verbose*"
        }

        It 'names a skipped term group when the term set is in none of the readable ones' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-ImportTermSetGroupId { $null }
            Mock -ModuleName SPListImport Get-PnPTermSet {
                if ("$($TermGroup.Id)" -eq '5c1a2b3d-4444-4a6b-8c7d-000000000004') { throw [System.ArgumentOutOfRangeException]::new('index') }
            }
            $err = { Convert-Value 'x' $taxonomy } | Should -Throw -ErrorId 'SPListImport.TermSetUnavailable' -PassThru
            $err.Exception.Message | Should -BeLike "*the group 'Corporate' (5c1a2b3d-4444-4a6b-8c7d-000000000004) cannot be read: ArgumentOutOfRangeException*"
        }

        It 'reports a missing term set as not found, not as a read error' {
            $missing = New-Field TaxonomyFieldType @{ InternalName = 'Topic'; TermSetId = '5c1a2b3d-8888-4a6b-8c7d-000000000008'; TermStoreId = $termStoreId; AnchorId = $null }
            $err = { Convert-Value 'x' $missing } | Should -Throw -ErrorId 'SPListImport.TermSetUnavailable' -PassThru
            $err.CategoryInfo.Category | Should -Be 'ObjectNotFound'
            $err.Exception.Message | Should -BeLike '*was not found in the term store*'
        }

        It 'names both steps when the term tree and Get-PnPTerm fail' {
            Mock -ModuleName SPListImport Read-ImportTermSetTree { throw [System.ArgumentOutOfRangeException]::new('index') }
            Mock -ModuleName SPListImport Get-PnPTerm { throw [System.UnauthorizedAccessException]::new('Access denied.') }
            $err = { Convert-Value 'x' $taxonomy } | Should -Throw -ErrorId 'SPListImport.TermSetUnavailable' -PassThru
            $err.Exception.Message | Should -BeLike '*reading the term tree by ID failed*'
            $err.Exception.Message | Should -BeLike '*Get-PnPTerm (term group 5c1a2b3d-4444-4a6b-8c7d-000000000004) failed: UnauthorizedAccessException: Access denied.*'
        }
    }

    Context 'ambiguity and availability' {
        It 'reports term-ambiguous for a label at two positions, listing both paths' {
            $result = Convert-Value 'Berlin' $taxonomy
            Get-Code $result | Should -Be 'term-ambiguous'
            $result.Issues[0].Message | Should -BeLike '*Europe > Germany > Berlin; USA > New Hampshire > Berlin*'
        }

        It 'resolves the ambiguity with a path' {
            (Convert-Value 'Germany > Berlin' $taxonomy).Value | Should -Be '00000000-0000-0000-0000-0000000000b1'
        }

        It 'reports <Code> for <Term>' -ForEach @(
            @{ Term = 'Bonn'; Code = 'term-deprecated' }
            @{ Term = 'Hamburg'; Code = 'term-not-available' }
        ) {
            $result = Convert-Value $Term $taxonomy
            Get-Code $result | Should -Be $Code
            $result.Value | Should -BeNullOrEmpty
        }

        It 'never creates a term, even when the term set is open' {
            Get-Code (Convert-Value 'Atlantis' $taxonomy) | Should -Be 'term-not-found'
            Should -Invoke -ModuleName SPListImport New-PnPTerm -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport New-PnPTermSet -Times 0 -Exactly
        }
    }
}

Describe 'Multi-value resolution' {
    BeforeEach { Register-ResolverMock }

    It 'reports each unresolved item of a UserMulti value with its own issue' {
        $field = New-Field UserMulti @{ InternalName = 'Team'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
        $result = Convert-Value "adele.vance@$domain; nobody@$domain; alex.wilber@$domain" $field
        Get-Code $result | Should -Be 'user-not-found'
        $result.Issues[0].Value | Should -Be "nobody@$domain"
        $result.Value | Should -BeNullOrEmpty
    }

    It 'resolves a UserMulti list to user IDs' {
        $field = New-Field UserMulti @{ InternalName = 'Team'; UserSelectionMode = 'PeopleAndGroups'; UserSelectionGroup = 0 }
        $result = Convert-Value @("adele.vance@$domain", 'Project Members') $field
        $result.Value | Should -Be @(11, 6)
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'resolves LookupMulti and reports the unknown item' {
        $field = New-Field LookupMulti @{ InternalName = 'Projects'; LookupList = $lookupListId.ToString(); LookupField = 'Title' }
        (Convert-Value 'Beta;Gamma' $field).Value | Should -Be @(3, 4)
        $result = Convert-Value 'Beta;Delta' $field
        Get-Code $result | Should -Be 'lookup-not-found'
        $result.Issues[0].Value | Should -Be 'Delta'
    }

    It 'resolves TaxonomyFieldTypeMulti to term GUIDs' {
        $field = New-Field TaxonomyFieldTypeMulti @{ InternalName = 'Regions'; TermSetId = $termSetId; TermStoreId = $termStoreId; AnchorId = $null }
        $result = Convert-Value 'Germany; Japan' $field
        $result.Value | Should -Be @('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c2')
    }

    It 'rejects several items for a single-value <Type> field' -ForEach @(
        @{ Type = 'User'; Values = @('adele.vance@contoso.example.com', 'alex.wilber@contoso.example.com') }
        @{ Type = 'Lookup'; Values = @('Beta', 'Gamma') }
        @{ Type = 'TaxonomyFieldType'; Values = @('Germany', 'Japan') }
    ) {
        $field = New-Field $Type @{ LookupList = $lookupListId.ToString(); LookupField = 'Title'; TermSetId = $termSetId; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
        Get-Code (Convert-Value $Values $field) | Should -Be 'multiple-values-not-allowed'
    }
}

Describe 'SharePoint export values: lookups and multi-value resolvers' {
    BeforeEach { Register-ResolverMock }

    BeforeAll {
        $script:single = New-Field Lookup @{ InternalName = 'Project'; LookupList = $lookupListId.ToString(); LookupField = 'Title' }
        $script:multi = New-Field LookupMulti @{ InternalName = 'Projects'; LookupList = $lookupListId.ToString(); LookupField = 'Title' }
    }

    It 'reads one Label;#ID pair as its label and ignores the source ID' {
        $result = Convert-Value 'Beta;#17' $single (New-Settings -Export)
        $result.Value | Should -Be 3
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'reads several pairs of a LookupMulti value as their labels' {
        $result = Convert-Value 'Beta;#17;#Gamma;#23' $multi (New-Settings -Export)
        $result.Value | Should -Be @(3, 4)
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'rejects several pairs for a single-value Lookup field' {
        Get-Code (Convert-Value 'Beta;#17;#Gamma;#23' $single (New-Settings -Export)) | Should -Be 'multiple-values-not-allowed'
    }

    It 'reports a label the lookup list does not have, without the ID' {
        $result = Convert-Value 'Delta;#4' $single (New-Settings -Export)
        Get-Code $result | Should -Be 'lookup-not-found'
        $result.Issues[0].Value | Should -Be 'Delta'
    }

    It 'ignores a leading and a trailing ;#' {
        (Convert-Value ';#Beta;#17;#Gamma;#23;#' $multi (New-Settings -Export)).Value | Should -Be @(3, 4)
    }

    It 'reads a value without pairs as before' {
        (Convert-Value 'Beta' $single (New-Settings -Export)).Value | Should -Be 3
    }

    It 'splits a LookupMulti value without IDs at ;#' {
        (Convert-Value 'Beta;#Gamma' $multi (New-Settings -Export)).Value | Should -Be @(3, 4)
    }

    It 'leaves <Case> unchanged' -ForEach @(
        @{ Case = 'an odd part count'; Value = 'Beta;#17;#Gamma'; Expected = @('Beta', '17', 'Gamma') }
        @{ Case = 'a non-numeric ID'; Value = 'Beta;#x7'; Expected = @('Beta', 'x7') }
    ) {
        $converted = & (Get-Module SPListImport) {
            param($V, $F, $S) ConvertFrom-ImportExportNotation -Value $V -Field $F -Settings $S
        } $Value $single (New-Settings -Export)
        $converted | Should -BeExactly $Value
        # As a LookupMulti value it is only split at ;#.
        $items = & (Get-Module SPListImport) {
            param($V, $F, $S) (Get-ImportValueItem -Value $V -Field $F -Settings $S).Items
        } $Value $multi (New-Settings -Export)
        $items | Should -Be $Expected
    }

    It 'leaves the notation unchanged without the option' {
        $converted = & (Get-Module SPListImport) {
            param($V, $F, $S) ConvertFrom-ImportExportNotation -Value $V -Field $F -Settings $S
        } 'Beta;#17' $single (New-Settings)
        $converted | Should -BeExactly 'Beta;#17'
    }

    It 'splits a UserMulti value at ;#' {
        $field = New-Field UserMulti @{ InternalName = 'Team'; UserSelectionMode = 'PeopleOnly'; UserSelectionGroup = 0 }
        $result = Convert-Value "adele.vance@$domain;#alex.wilber@$domain" $field (New-Settings -Export)
        $result.Value | Should -Be @(11, 12)
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'splits a TaxonomyFieldTypeMulti value at ;#' {
        $field = New-Field TaxonomyFieldTypeMulti @{ InternalName = 'Regions'; TermSetId = $termSetId; TermStoreId = $termStoreId; AnchorId = $null }
        $result = Convert-Value 'Germany;#Japan' $field (New-Settings -Export)
        $result.Value | Should -Be @('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c2')
    }
}

Describe 'Term tree reader (CSOM)' {
    BeforeAll {
        function New-FakeTerm {
            param([string] $Name, [string] $Id, [object[]] $Children = @(), [string[]] $Labels = @())
            [pscustomobject]@{
                Id                    = [guid] $Id
                Name                  = $Name
                IsDeprecated          = $false
                IsAvailableForTagging = $true
                TermsCount            = $Children.Count
                Labels                = @(@($Name) + $Labels | ForEach-Object { [pscustomobject]@{ Value = $_ } })
                Terms                 = $Children
            }
        }

        function New-FakeSession {
            param([object[]] $Roots, [switch] $Missing)
            $context = [pscustomobject]@{ Loads = 0; Queries = 0 }
            $context | Add-Member ScriptMethod Load { param($Object) $this.Loads++ }
            $context | Add-Member ScriptMethod ExecuteQuery { $this.Queries++ }
            $termSet = [pscustomobject]@{ ServerObjectIsNull = [bool] $Missing; Terms = $Roots }
            $termStore = [pscustomobject]@{ TermSet = $termSet }
            $termStore | Add-Member ScriptMethod GetTermSet { param($Id) $this.TermSet }
            $stores = [pscustomobject]@{ Store = $termStore }
            $stores | Add-Member ScriptMethod GetById { param($Id) $this.Store }
            $session = [pscustomobject]@{ Context = $context; TermStores = $stores; Store = $termStore }
            $session | Add-Member ScriptMethod GetDefaultSiteCollectionTermStore { $this.Store }
            $session
        }

        $script:field = [pscustomobject]@{ InternalName = 'Region'; TermSetId = '5c1a2b3d-1111-4a6b-8c7d-000000000001'; TermStoreId = '5c1a2b3d-2222-4a6b-8c7d-000000000002' }
    }

    It 'reads the tree level by level, with labels' {
        $script:session = New-FakeSession -Roots @(
            New-FakeTerm 'Europe' '00000000-0000-0000-0000-0000000000e1' -Children @(
                New-FakeTerm 'Germany' '00000000-0000-0000-0000-0000000000d1' -Labels 'Deutschland' -Children @(
                    New-FakeTerm 'Berlin' '00000000-0000-0000-0000-0000000000b1'
                )
            )
            New-FakeTerm 'Asia' '00000000-0000-0000-0000-0000000000c1'
        )
        Mock -ModuleName SPListImport Get-PnPTaxonomySession { $script:session }
        $tree = InModuleScope SPListImport -Parameters @{ F = $script:field } { Read-ImportTermSetTree -Field $F -Connection @{} }

        $tree.Found | Should -BeTrue
        @($tree.Terms).Count | Should -Be 2
        $europe = $tree.Terms[0]
        $europe.Name | Should -Be 'Europe'
        $germany = $europe.Terms[0]
        $germany.Labels.Value | Should -Be @('Germany', 'Deutschland')
        $germany.Terms[0].Name | Should -Be 'Berlin'
        $germany.Terms[0].Id | Should -Be ([guid] '00000000-0000-0000-0000-0000000000b1')
        # 1 request for the term set, then 2 per level (terms, labels) for 3 levels.
        $script:session.Context.Queries | Should -Be 7
    }

    It 'loads in chunks' {
        $script:session = New-FakeSession -Roots @(1..5 | ForEach-Object { New-FakeTerm "T$_" ('00000000-0000-0000-0000-00000000000' + $_) })
        Mock -ModuleName SPListImport Get-PnPTaxonomySession { $script:session }
        $tree = InModuleScope SPListImport -Parameters @{ F = $script:field } {
            $saved = $script:TermLoadChunkSize
            $script:TermLoadChunkSize = 2
            try { Read-ImportTermSetTree -Field $F -Connection @{} } finally { $script:TermLoadChunkSize = $saved }
        }
        @($tree.Terms).Count | Should -Be 5
        # 1 for the term set, 1 for the root collection, 3 chunks of labels.
        $script:session.Context.Queries | Should -Be 5
    }

    It 'reports a missing term set as not found' {
        $script:session = New-FakeSession -Roots @() -Missing
        Mock -ModuleName SPListImport Get-PnPTaxonomySession { $script:session }
        $tree = InModuleScope SPListImport -Parameters @{ F = $script:field } { Read-ImportTermSetTree -Field $F -Connection @{} }
        $tree.Found | Should -BeFalse
    }
}
