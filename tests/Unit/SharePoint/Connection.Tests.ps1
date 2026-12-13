BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = 'https://contoso.sharepoint.com/sites/projects'
    $script:clientId = '11111111-2222-3333-4444-555555555555'

    function New-TestContext([hashtable] $Bound = @{}) {
        $parameters = @{ SiteUrl = $script:siteUrl; List = 'Projects' }
        foreach ($key in $Bound.Keys) { $parameters[$key] = $Bound[$key] }
        $options = & (Get-Module SPListImport) { param($B) Get-ImportOption -BoundParameters $B } $parameters
        @{ Options = $options; Connection = $null; AuthenticationMethod = $null; Schema = $null; Records = [System.Collections.Generic.List[object]]::new() }
    }

    function New-ProfileTestContext([hashtable] $Connection, [hashtable] $Bound = @{}) {
        $importProfile = @{ schemaVersion = 2; siteUrl = $script:siteUrl; listName = 'Projects'; connection = $Connection }
        $options = & (Get-Module SPListImport) { param($B, $P) Get-ImportOption -BoundParameters $B -ImportProfile $P } $Bound $importProfile
        @{ Options = $options; Connection = $null; AuthenticationMethod = $null; Schema = $null; Records = [System.Collections.Generic.List[object]]::new() }
    }

    function Invoke-Connect([hashtable] $Context) {
        & (Get-Module SPListImport) { param($C) Connect-ImportTarget -Context $C } $Context
    }
}

Describe 'SharePoint Online URL check' {
    It 'accepts <_>' -ForEach @(
        'https://contoso.sharepoint.com/sites/projects', 'https://contoso.sharepoint.com', 'https://Contoso-Dev.SharePoint.com/teams/x/'
    ) {
        InModuleScope SPListImport -Parameters @{ U = $_ } { Test-SharePointOnlineUrl $U } | Should -BeTrue
    }

    It 'rejects <_>' -ForEach @(
        'https://sharepoint.contoso.local/sites/projects',   # on-premises
        'http://contoso.sharepoint.com/sites/projects',      # not https
        'https://contoso.sharepoint.de/sites/projects',      # retired Microsoft Cloud Deutschland
        'http://contoso.sharepoint.us/sites/projects',       # national cloud, not https
        'https://contoso.sharepoint.com.evil.example/sites/x',
        'https://contoso.sharepoint.us.example.com/sites/x',
        'https://contoso.notsharepoint.us/sites/x',
        'https://a.contoso.sharepoint.cn/sites/x',
        'contoso.sharepoint.com/sites/projects', ''
    ) {
        InModuleScope SPListImport -Parameters @{ U = $_ } { Test-SharePointOnlineUrl $U } | Should -BeFalse
    }

    It 'maps <Url> to <Environment>' -ForEach @(
        @{ Url = 'https://contoso.sharepoint.com/sites/projects'; Environment = 'Production' }
        @{ Url = 'https://contoso.sharepoint.us/sites/projects'; Environment = 'USGovernmentHigh' }
        @{ Url = 'https://Contoso.SharePoint-Mil.US/sites/projects/'; Environment = 'USGovernmentDoD' }
        @{ Url = 'https://contoso-dev.sharepoint.cn'; Environment = 'China' }
    ) {
        InModuleScope SPListImport -Parameters @{ U = $Url } { Test-SharePointOnlineUrl $U } | Should -BeTrue
        (InModuleScope SPListImport -Parameters @{ U = $Url } { Get-SharePointCloud $U }).AzureEnvironment | Should -Be $Environment
    }

    It 'stops an import with an on-premises URL before any PnP cmdlet is called' {
        Register-PnPMock
        $source = Join-Path $TestDrive 'a.csv'
        "Title`nA" | Set-Content $source
        { Import-SPListData -Path $source -SiteUrl 'https://sharepoint.contoso.local/sites/projects' -List 'Projects' -ClientId $clientId } |
            Should -Throw -ErrorId 'SPListImport.SiteNotSupported,Import-SPListData' -ExpectedMessage '*Only SharePoint Online*'
        @(Get-PnPMockCall).Count | Should -Be 0
    }

    It 'lists the supported host forms when it rejects a sharepoint.de site, before any PnP cmdlet is called' {
        Register-PnPMock
        $source = Join-Path $TestDrive 'de.csv'
        "Title`nA" | Set-Content $source
        $thrown = $null
        try {
            Import-SPListData -Path $source -SiteUrl 'https://contoso.sharepoint.de/sites/projects' -List 'Projects' -ClientId $clientId
        } catch { $thrown = $_ }
        $thrown.FullyQualifiedErrorId | Should -Be 'SPListImport.SiteNotSupported,Import-SPListData'
        foreach ($form in 'https://<tenant>.sharepoint.com/...', 'https://<tenant>.sharepoint.us/...',
            'https://<tenant>.sharepoint-mil.us/...', 'https://<tenant>.sharepoint.cn/...') {
            $thrown.Exception.Message | Should -BeLike "*$form*"
        }
        @(Get-PnPMockCall).Count | Should -Be 0
    }

    It 'checks the URL of a passed connection too' {
        Register-PnPMock
        $source = Join-Path $TestDrive 'b.csv'
        "Title`nA" | Set-Content $source
        $connection = New-PnPMockConnection -Url 'https://sharepoint.contoso.local/sites/projects'
        { Import-SPListData -Path $source -List 'Projects' -Connection $connection } |
            Should -Throw -ErrorId 'SPListImport.SiteNotSupported,Import-SPListData'
        @(Get-PnPMockCall).Count | Should -Be 0
    }
}

Describe 'Connection resolution' {
    BeforeEach {
        InModuleScope SPListImport { $script:ImportConnectionCache.Clear() }
    }

    It 'uses a passed connection without asking PnP for another' {
        Register-PnPMock
        $connection = New-PnPMockConnection -Url $siteUrl
        $context = New-TestContext @{ Connection = $connection }
        $result = Invoke-Connect $context
        [object]::ReferenceEquals($result, $connection) | Should -BeTrue
        $context.AuthenticationMethod | Should -Be 'ExistingConnection'
        @(Get-PnPMockCall).Count | Should -Be 0
    }

    It 'uses the current PnP connection to the same site (URL compared case-insensitively, without trailing slash)' {
        $current = New-PnPMockConnection -Url 'https://CONTOSO.sharepoint.com/sites/Projects/'
        Register-PnPMock -CurrentConnection $current
        $context = New-TestContext
        $result = Invoke-Connect $context
        [object]::ReferenceEquals($result, $current) | Should -BeTrue
        $context.AuthenticationMethod | Should -Be 'CurrentConnection'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'does not use the current connection when it points to another site' {
        Register-PnPMock -CurrentConnection (New-PnPMockConnection -Url 'https://contoso.sharepoint.com/sites/other')
        $null = Invoke-Connect (New-TestContext @{ ClientId = $clientId })
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 1 -Exactly
    }

    It 'signs in interactively with the client ID and -ReturnConnection, never -PersistLogin' {
        Register-PnPMock
        $context = New-TestContext @{ ClientId = $clientId }
        $result = Invoke-Connect $context

        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.Url | Should -Be $siteUrl
        $call.ClientId | Should -Be $clientId
        $call.Interactive | Should -BeTrue
        $call.ReturnConnection | Should -BeTrue
        $call.Keys | Should -Not -Contain 'PersistLogin'
        $call.Keys | Should -Not -Contain 'DeviceLogin'
        $context.AuthenticationMethod | Should -Be 'Interactive'
        $result.Url | Should -Be $siteUrl
    }

    It 'signs in with a device code when asked' {
        Register-PnPMock
        $null = Invoke-Connect (New-TestContext @{ ClientId = $clientId; DeviceLogin = [switch] $true })
        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.DeviceLogin | Should -BeTrue
        $call.Keys | Should -Not -Contain 'Interactive'
        $call.Keys | Should -Not -Contain 'PersistLogin'
    }

    It 'signs in app-only with a certificate thumbprint' {
        Register-PnPMock
        $null = Invoke-Connect (New-TestContext @{ ClientId = $clientId; Tenant = 'contoso.onmicrosoft.com'; CertificateThumbprint = 'ABCDEF0123456789' })
        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.Thumbprint | Should -Be 'ABCDEF0123456789'
        $call.Tenant | Should -Be 'contoso.onmicrosoft.com'
        $call.Keys | Should -Not -Contain 'Interactive'
        $call.Keys | Should -Not -Contain 'PersistLogin'
    }

    It 'signs in app-only with a certificate file and a secure-string password' {
        Register-PnPMock
        $password = ConvertTo-SecureString 'FICTIONAL-CERT-PASSWORD' -AsPlainText -Force
        $null = Invoke-Connect (New-TestContext @{
                ClientId = $clientId; Tenant = 'contoso.onmicrosoft.com'
                CertificatePath = '/certs/app.pfx'; CertificatePassword = $password
            })
        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.CertificatePath | Should -Be '/certs/app.pfx'
        $call.CertificatePassword | Should -BeOfType ([securestring])
        $call.Keys | Should -Not -Contain 'PersistLogin'
    }

    It 'requires the tenant for certificate sign-in, before connecting' {
        Register-PnPMock
        { Invoke-Connect (New-TestContext @{ ClientId = $clientId; CertificateThumbprint = 'ABCDEF' }) } |
            Should -Throw -ErrorId 'SPListImport.TenantRequired'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'passes no -AzureEnvironment for a worldwide site' {
        Register-PnPMock
        $null = Invoke-Connect (New-TestContext @{ ClientId = $clientId })
        (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters.Keys | Should -Not -Contain 'AzureEnvironment'
    }

    It 'signs in to <Environment> for <Url> (<Method>)' -ForEach @(
        foreach ($cloud in @(
                @{ Url = 'https://contoso.sharepoint.us/sites/projects'; Environment = 'USGovernmentHigh'; Name = 'US Government GCC High' }
                @{ Url = 'https://contoso.sharepoint-mil.us/sites/projects'; Environment = 'USGovernmentDoD'; Name = 'US Government DoD' }
                @{ Url = 'https://contoso.sharepoint.cn/sites/projects'; Environment = 'China'; Name = 'China (21Vianet)' }
            )) {
            foreach ($method in @(
                    @{ Method = 'Interactive'; Bound = @{}; Key = 'Interactive' }
                    @{ Method = 'DeviceLogin'; Bound = @{ DeviceLogin = [switch] $true }; Key = 'DeviceLogin' }
                    @{ Method = 'CertificateThumbprint'; Bound = @{ Tenant = 'contoso.onmicrosoft.com'; CertificateThumbprint = 'ABCDEF0123456789' }; Key = 'Thumbprint' }
                    @{ Method = 'CertificateFile'; Bound = @{ Tenant = 'contoso.onmicrosoft.com'; CertificatePath = '/certs/app.pfx' }; Key = 'CertificatePath' }
                )) {
                $cloud + $method
            }
        }
    ) {
        Register-PnPMock
        $context = New-TestContext (@{ SiteUrl = $Url; ClientId = $clientId } + $Bound)
        $null = Invoke-Connect $context

        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.Url | Should -Be $Url
        $call.AzureEnvironment | Should -Be $Environment
        $call.Keys | Should -Contain $Key
        $call.Keys | Should -Not -Contain 'PersistLogin'
        $context.AuthenticationMethod | Should -Be $Method
    }

    It 'names the national cloud in the verbose sign-in line' {
        Register-PnPMock
        $context = New-TestContext @{ SiteUrl = 'https://contoso.sharepoint.us/sites/projects'; ClientId = $clientId }
        $records = & (Get-Module SPListImport) { param($C) Connect-ImportTarget -Context $C -Verbose } $context 4>&1
        $line = @($records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object Message) -match '^Signing in'
        $line | Should -HaveCount 1
        $line[0] | Should -BeLike '*(Interactive, US Government GCC High, client ID*'
    }

    It 'uses a passed connection to a national-cloud site without signing in' {
        Register-PnPMock
        $connection = New-PnPMockConnection -Url 'https://contoso.sharepoint.cn/sites/projects'
        $context = New-TestContext @{ SiteUrl = 'https://contoso.sharepoint.cn/sites/projects'; Connection = $connection }
        $result = Invoke-Connect $context
        [object]::ReferenceEquals($result, $connection) | Should -BeTrue
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'uses the current PnP connection to a national-cloud site without signing in' {
        $current = New-PnPMockConnection -Url 'https://contoso.sharepoint-mil.us/sites/projects'
        Register-PnPMock -CurrentConnection $current
        $context = New-TestContext @{ SiteUrl = 'https://contoso.sharepoint-mil.us/sites/projects'; ClientId = $clientId }
        $result = Invoke-Connect $context
        [object]::ReferenceEquals($result, $current) | Should -BeTrue
        $context.AuthenticationMethod | Should -Be 'CurrentConnection'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'reuses a connection it created for a second import to the same site' {
        Register-PnPMock
        $first = Invoke-Connect (New-TestContext @{ ClientId = $clientId })
        $context = New-TestContext @{ ClientId = $clientId }
        $second = Invoke-Connect $context

        [object]::ReferenceEquals($first, $second) | Should -BeTrue
        $context.AuthenticationMethod | Should -Be 'SessionConnection'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 1 -Exactly
    }

    It 'fails without a client ID before any sign-in' {
        Register-PnPMock
        { Invoke-Connect (New-TestContext) } |
            Should -Throw -ErrorId 'SPListImport.ClientIdRequired' -ExpectedMessage '*Entra ID app registration*'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'signs in app-only with the client ID, tenant and thumbprint of a version 2 profile' {
        Register-PnPMock
        $context = New-ProfileTestContext @{
            clientId = $clientId; tenant = 'contoso.onmicrosoft.com'; certificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
        }
        $null = Invoke-Connect $context
        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.ClientId | Should -Be $clientId
        $call.Tenant | Should -Be 'contoso.onmicrosoft.com'
        $call.Thumbprint | Should -Be '0123456789ABCDEF0123456789ABCDEF01234567'
        $call.Keys | Should -Not -Contain 'Interactive'
        $context.AuthenticationMethod | Should -Be 'CertificateThumbprint'
    }

    It 'signs in with device login instead of the profile certificate when -DeviceLogin is passed' {
        Register-PnPMock
        $context = New-ProfileTestContext @{
            clientId = $clientId; tenant = 'contoso.onmicrosoft.com'; certificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
        } @{ DeviceLogin = [switch] $true }
        $null = Invoke-Connect $context
        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.DeviceLogin | Should -BeTrue
        $call.Keys | Should -Not -Contain 'Thumbprint'
        $context.AuthenticationMethod | Should -Be 'DeviceLogin'
    }

    It 'uses a passed connection and never signs in with the profile settings' {
        Register-PnPMock
        $connection = New-PnPMockConnection -Url $siteUrl
        $context = New-ProfileTestContext @{ clientId = $clientId; deviceLogin = $true } @{ Connection = $connection }
        $result = Invoke-Connect $context
        [object]::ReferenceEquals($result, $connection) | Should -BeTrue
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'signs in unattended from a version 2 profile file through Import-SPListData' {
        Register-PnPMock
        $profilePath = Join-Path $TestDrive 'unattended.json'
        @{
            schemaVersion = 2; siteUrl = $siteUrl; listName = 'Projects'
            connection    = @{ clientId = $clientId; tenant = 'contoso.onmicrosoft.com'; certificatePath = 'import.pfx' }
        } | ConvertTo-Json | Set-Content $profilePath
        $source = Join-Path $TestDrive 'u.csv'
        "Title`nA" | Set-Content $source

        $null = try { Import-SPListData -ProfilePath $profilePath -Path $source -ReportDirectory (Join-Path $TestDrive 'r') 3>$null 6>$null } catch { }

        $call = (Get-PnPMockCall -Command 'Connect-PnPOnline').Parameters
        $call.ClientId | Should -Be $clientId
        $call.CertificatePath | Should -Be (Join-Path $TestDrive 'import.pfx')
        $call.Keys | Should -Not -Contain 'Interactive'
    }

    It 'rejects a profile with a secret before connecting, naming the key but not the value' {
        Register-PnPMock
        $profilePath = Join-Path $TestDrive 'secret-profile.json'
        '{ "schemaVersion": 1, "siteUrl": "https://contoso.sharepoint.com/sites/projects", "listName": "Projects",
           "certificatePassword": "FICTIONAL-SECRET-1", "connection": { "accessToken": "FICTIONAL-SECRET-2" } }' |
            Set-Content $profilePath
        $source = Join-Path $TestDrive 'c.csv'
        "Title`nA" | Set-Content $source

        $record = try { Import-SPListData -ProfilePath $profilePath -Path $source -ClientId $clientId } catch { $_ }

        $record.FullyQualifiedErrorId | Should -Be 'SPListImport.ProfileInvalid,Import-SPListData'
        $record.Exception.Message | Should -BeLike '*/certificatePassword*'
        $record.Exception.Message | Should -BeLike '*/connection*'
        $record.Exception.Message | Should -Not -BeLike '*FICTIONAL-SECRET*'
        @(Get-PnPMockCall).Count | Should -Be 0
    }
}

Describe 'Target list resolution' {
    It 'returns the list when it exists' {
        Register-PnPMock -ListTitle 'Projects'
        $list = InModuleScope SPListImport { Resolve-ImportTargetList -List 'Projects' -Connection $null -SiteUrl 'https://contoso.sharepoint.com/sites/projects' }
        $list.Title | Should -Be 'Projects'
        "$((Get-PnPMockCall -Command 'Get-PnPList').Parameters.Identity)" | Should -Be 'Projects'
    }

    It 'reports a missing list' {
        Register-PnPMock -NoList
        { InModuleScope SPListImport { Resolve-ImportTargetList -List 'Projcts' -Connection $null -SiteUrl 'https://contoso.sharepoint.com/sites/projects' } } |
            Should -Throw -ErrorId 'SPListImport.ListNotFound' -ExpectedMessage "*'Projcts' was not found on https://contoso.sharepoint.com/sites/projects*"
    }

    It 'rejects a document library' {
        Register-PnPMock -List ([pscustomobject]@{ Title = 'Shared Documents'; BaseType = 'DocumentLibrary'; EffectiveBasePermissions = New-PnPMockPermission })
        { InModuleScope SPListImport { Resolve-ImportTargetList -List 'Shared Documents' -Connection $null -SiteUrl 'https://contoso.sharepoint.com/sites/projects' } } |
            Should -Throw -ErrorId 'SPListImport.ListIsLibrary' -ExpectedMessage '*document librar*not supported in V1*'
    }

    It 'reports access denied separately' {
        Register-PnPMock
        Mock -ModuleName SPListImport Get-PnPList { throw [System.UnauthorizedAccessException]::new('Access denied.') }
        { InModuleScope SPListImport { Resolve-ImportTargetList -List 'Projects' -Connection $null -SiteUrl 'https://contoso.sharepoint.com/sites/projects' } } |
            Should -Throw -ErrorId 'SPListImport.ListAccessDenied' -ExpectedMessage "*cannot be read with this connection's permissions*"
    }

    It 'wraps other read errors' {
        Register-PnPMock
        Mock -ModuleName SPListImport Get-PnPList { throw [System.Net.Http.HttpRequestException]::new('Name or service not known') }
        { InModuleScope SPListImport { Resolve-ImportTargetList -List 'Projects' -Connection $null -SiteUrl 'https://contoso.sharepoint.com/sites/projects' } } |
            Should -Throw -ErrorId 'SPListImport.ListReadFailed'
    }
}

Describe 'Add permission' {
    BeforeAll {
        function Invoke-Schema([hashtable] $Bound) {
            $context = New-TestContext $Bound
            $context.Connection = New-PnPMockConnection -Url $script:siteUrl
            & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 3>&1 6>$null
            $context
        }
    }

    It 'warns in a dry run when the identity cannot add items, and completes' {
        Register-PnPMock -Permission 'ViewListItems' -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text')
        $output = @(Invoke-Schema @{})
        $warning = $output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }
        "$warning" | Should -BeLike "*cannot add items to the list 'Projects'*"
        ($output | Where-Object { $_ -is [hashtable] }).Schema.CanAddItems | Should -BeFalse
    }

    It 'stops a real import before anything is written' {
        Register-PnPMock -Permission 'ViewListItems'
        { Invoke-Schema @{ Execute = [switch] $true } } | Should -Throw -ErrorId 'SPListImport.AddPermissionMissing'
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Get-PnPField -Times 0 -Exactly
    }

    It 'stays silent when the identity can add items' {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text')
        $output = @(Invoke-Schema @{})
        @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 0
    }
}

Describe 'Edit permission (edit-permission-check)' {
    BeforeAll {
        function Invoke-Schema([hashtable] $Bound) {
            $context = New-TestContext $Bound
            $context.Connection = New-PnPMockConnection -Url $script:siteUrl
            & (Get-Module SPListImport) { param($C) Get-ImportTargetSchema -Context $C } $context 3>&1 6>$null
            $context
        }
        function Get-Warning($Output) { @($Output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object { "$_" }) }
        $script:title = @(New-PnPMockField -InternalName 'Title' -Type 'Text')
    }

    It 'warns in an upsert dry run when the identity cannot edit items, and completes' {
        Register-PnPMock -Permission 'ViewListItems', 'AddListItems' -Field $script:title
        $output = @(Invoke-Schema @{ WriteMode = 'upsert'; KeyFields = 'Title' })
        $warnings = @(Get-Warning $output)
        $warnings.Count | Should -Be 1
        $warnings[0] | Should -BeLike "*cannot edit items of the list 'Projects'*write mode 'upsert'*A real import would stop before writing."
        $schema = ($output | Where-Object { $_ -is [hashtable] }).Schema
        $schema.CanEditItems | Should -BeFalse
        $schema.CanAddItems | Should -BeTrue
    }

    It 'stops a real <Mode> import before fields or items are read' -ForEach @(@{ Mode = 'update' }, @{ Mode = 'upsert' }) {
        Register-PnPMock -Permission 'ViewListItems', 'AddListItems' -Field $script:title
        Mock -ModuleName SPListImport Get-PnPListItem {}
        Mock -ModuleName SPListImport Set-PnPListItem {}
        { Invoke-Schema @{ Execute = [switch] $true; WriteMode = $Mode; KeyFields = 'Title' } } |
            Should -Throw -ErrorId 'SPListImport.EditPermissionMissing' -ExpectedMessage "*write mode '$Mode'*Nothing was written."
        foreach ($command in 'Get-PnPField', 'Get-PnPListItem', 'Add-PnPListItem', 'Set-PnPListItem') {
            Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly
        }
    }

    It 'runs an update without the add permission' {
        Register-PnPMock -Permission 'ViewListItems', 'EditListItems' -Field $script:title
        $output = @(Invoke-Schema @{ Execute = [switch] $true; WriteMode = 'update'; KeyFields = 'Title' })
        (Get-Warning $output).Count | Should -Be 0
        $schema = ($output | Where-Object { $_ -is [hashtable] }).Schema
        $schema.CanAddItems | Should -BeFalse
        $schema.CanEditItems | Should -BeTrue
    }

    It 'does not check the edit permission in write mode insert' {
        Register-PnPMock -Permission 'ViewListItems', 'AddListItems' -Field $script:title
        $output = @(Invoke-Schema @{ Execute = [switch] $true })
        (Get-Warning $output).Count | Should -Be 0
        ($output | Where-Object { $_ -is [hashtable] }).Schema.CanEditItems | Should -BeNullOrEmpty
    }

    It 'reports the missing add permission first when an upsert has neither' {
        Register-PnPMock -Permission 'ViewListItems' -Field $script:title
        { Invoke-Schema @{ Execute = [switch] $true; WriteMode = 'upsert'; KeyFields = 'Title' } } |
            Should -Throw -ErrorId 'SPListImport.AddPermissionMissing'
    }

    It 'warns about both permissions in an upsert dry run that has neither' {
        Register-PnPMock -Permission 'ViewListItems' -Field $script:title
        $warnings = @(Get-Warning @(Invoke-Schema @{ WriteMode = 'upsert'; KeyFields = 'Title' }))
        $warnings.Count | Should -Be 2
        $warnings[0] | Should -BeLike '*cannot add items*'
        $warnings[1] | Should -BeLike '*cannot edit items*'
    }
}

Describe 'No secrets in the output' {
    It 'never writes the certificate password or a token to any output stream or error, but names site, list and client ID' {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text')
        InModuleScope SPListImport { $script:ImportConnectionCache.Clear() }
        $source = Join-Path $TestDrive 'd.csv'
        "Title`nA" | Set-Content $source
        $secret = 'FICTIONAL-CERT-PASSWORD-42'
        $password = ConvertTo-SecureString $secret -AsPlainText -Force
        $reportDirectory = Join-Path $TestDrive 'reports'

        # The run ends at the mapping stage (not implemented yet); everything
        # up to there, including schema discovery, is real.
        $output = & {
            try {
                Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ClientId $clientId `
                    -Tenant 'contoso.onmicrosoft.com' -CertificatePath '/certs/app.pfx' -CertificatePassword $password `
                    -ReportDirectory $reportDirectory -Verbose -InformationAction Continue
            } catch { $_ }
        } *>&1 | Out-String -Width 500

        $output | Should -Not -BeLike "*$secret*"
        $output | Should -Not -Match '(?i)eyJ[a-z0-9_-]{10,}'   # JWT-shaped token
        $output | Should -BeLike "*$siteUrl*"
        $output | Should -BeLike "*$clientId*"
        $output | Should -BeLike "*Projects*"
        $files = @(Get-ChildItem $TestDrive -Recurse -File | Where-Object { (Get-Content $_.FullName -Raw) -like "*$secret*" })
        $files.Count | Should -Be 0
    }
}

Describe 'Connection documentation' {
    It 'documents only parameters that Import-SPListData has' {
        $doc = Get-Content (Join-Path $PSScriptRoot '../../../docs/sharepoint-connection.md') -Raw
        $documented = [regex]::Matches($doc, '`-([A-Z][A-Za-z]+)`') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
        $documented.Count | Should -BeGreaterThan 5
        $parameters = (Get-Command Import-SPListData).Parameters.Keys
        foreach ($name in $documented | Where-Object { $_ -notin 'PersistLogin', 'ReturnConnection' }) {
            $parameters | Should -Contain $name -Because "docs/sharepoint-connection.md mentions -$name"
        }
    }
}
