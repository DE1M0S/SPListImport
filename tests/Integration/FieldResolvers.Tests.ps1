# Opt-in integration test of the field resolvers against the real test list.
# Configuration and the required test list: tests/Integration/README.md.
# The test only reads: it resolves values in dry-run mode and checks that the
# site's users are unchanged afterwards.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
    $script:hasUser = [bool] $env:SPLISTIMPORT_IT_USER
    $script:hasTerm = [bool] $env:SPLISTIMPORT_IT_TERM
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }

    function Resolve-Value($Value, $Field) {
        & (Get-Module SPListImport) {
            param($V, $F, $S) ConvertTo-ImportFieldValue -Value $V -Field $F -Settings $S
        } $Value $Field $script:settings
    }
}

Describe 'Field resolvers against a real test list' -Skip:(-not $configured) {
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
            Get-ImportTargetSchema -Context $context 6>$null
            $context
        } $bound
        $script:connection = $context.Connection
        $script:settings = & (Get-Module SPListImport) {
            param($C) New-ImportConversionSetting -Connection $C.Connection -TimeZone $C.Schema.TimeZone.TimeZoneInfo
        } $context
        $script:byName = @{}
        foreach ($field in $context.Schema.Fields) { $byName[$field.InternalName] = $field }
        $script:usersBefore = @(Get-PnPUser -Connection $connection | ForEach-Object LoginName | Sort-Object)
    }

    AfterAll {
        if ($connection) {
            $after = @(Get-PnPUser -Connection $connection | ForEach-Object LoginName | Sort-Object)
            $after | Should -Be $usersBefore -Because 'resolution never adds users in a dry run'
        }
    }

    It 'resolves an existing user (SPLISTIMPORT_IT_USER) to a user ID' -Skip:(-not $hasUser) {
        $result = Resolve-Value $env:SPLISTIMPORT_IT_USER $byName['ItUser']
        @($result.Issues | Where-Object Severity -EQ 'Error') | Should -BeNullOrEmpty
        if ($result.Value.PSObject.TypeNames -contains 'SPListImport.PendingUser') {
            $result.Issues.Code | Should -Be 'user-will-be-added'
        } else {
            $result.Value | Should -BeOfType ([int])
        }
    }

    It 'reports an unknown user as user-not-found' -Skip:(-not $hasUser) {
        $domain = $env:SPLISTIMPORT_IT_USER.Split('@')[-1]
        $result = Resolve-Value "spl-unknown-$([guid]::NewGuid().ToString('N').Substring(0, 12))@$domain" $byName['ItUser']
        $result.Issues.Code | Should -Be 'user-not-found'
    }

    It 'resolves the display name of SPLISTIMPORT_IT_USER to the same user, with resolveUserDisplayNames' -Skip:(-not $hasUser) {
        # The picker's DisplayText for the e-mail address is the display name to look up.
        $body = @{ queryParams = @{ QueryString = $env:SPLISTIMPORT_IT_USER; PrincipalSource = 15; PrincipalType = 1; AllowEmailAddresses = $false; AllowMultipleEntities = $false; MaximumEntitySuggestions = 10 } }
        $response = Invoke-PnPSPRestMethod -Method Post -Connection $connection -Content $body `
            -Url '/_api/SP.UI.ApplicationPages.ClientPeoplePickerWebServiceInterface.clientPeoplePickerResolveUser'
        $payload = if ($response.value) { $response.value } else { $response }
        $entity = if ($payload -is [string]) { $payload | ConvertFrom-Json } else { $payload }
        $entity.IsResolved | Should -BeTrue
        $displayName = "$($entity.DisplayText)".Trim()
        $displayName | Should -Not -BeNullOrEmpty

        $byEmail = Resolve-Value $env:SPLISTIMPORT_IT_USER $byName['ItUser']
        $named = & (Get-Module SPListImport) {
            param($C) New-ImportConversionSetting -Connection $C.Connection -TimeZone $C.Schema.TimeZone.TimeZoneInfo -ResolveUserDisplayNames $true
        } $context
        $byDisplayName = & (Get-Module SPListImport) {
            param($V, $F, $S) ConvertTo-ImportFieldValue -Value $V -Field $F -Settings $S
        } $displayName $byName['ItUser'] $named

        @($byDisplayName.Issues | Where-Object Severity -EQ 'Error').Code | Should -BeNullOrEmpty -Because 'the test user needs a display name no other person in the tenant has'
        $byDisplayName.DisplayNameMatches.Count | Should -Be 1
        if ($byEmail.Value -is [int]) {
            $byDisplayName.Value | Should -Be $byEmail.Value
            # Design risk: the picker's DisplayText must equal the site user's Title.
            "$((Get-PnPUser -Identity $byEmail.Value -Connection $connection).Title)".Trim() | Should -Be $displayName
        } else {
            $byDisplayName.Value.LoginName | Should -Be $byEmail.Value.LoginName
        }
    }

    It 'resolves a value of the lookup list to its item ID' {
        $field = $byName['ItLookup']
        $items = @(Get-PnPListItem -List ([guid] $field.LookupList) -Fields 'ID', 'Title' -PageSize 500 -Connection $connection)
        $unique = $items | Group-Object { "$($_.FieldValues['Title'])".Trim().ToLowerInvariant() } | Where-Object Count -EQ 1 | Select-Object -First 1
        $unique | Should -Not -BeNullOrEmpty -Because 'the lookup list needs one item with a unique title'
        $item = $unique.Group[0]

        $result = Resolve-Value $item.FieldValues['Title'] $field
        $result.Issues | Should -BeNullOrEmpty
        $result.Value | Should -Be $item.Id
    }

    It 'resolves a term label (SPLISTIMPORT_IT_TERM) of the term set to its GUID' -Skip:(-not $hasTerm) {
        $field = $byName['ItTaxonomy']
        $result = Resolve-Value $env:SPLISTIMPORT_IT_TERM $field
        $result.Issues | Should -BeNullOrEmpty
        $term = Get-PnPTerm -Identity ([guid] $result.Value) -TermStore ([guid] $field.TermStoreId) -Connection $connection
        $term.Name | Should -Be ($env:SPLISTIMPORT_IT_TERM.Split('>')[-1].Trim())
    }
}
