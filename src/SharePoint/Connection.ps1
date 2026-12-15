# SharePoint connection (sharepoint-connection): URL check, connection
# resolution and reuse, target list resolution, add-permission check.
#
# Never passes -PersistLogin (no persistent token cache) and has no
# client-secret path (design D2). Error messages name sites, lists and keys,
# never secrets.

# Connections this module created, keyed by normalized site URL (design D1).
# Lives as long as the module, i.e. the PowerShell session.
$script:ImportConnectionCache = @{}

# Supported SharePoint Online clouds by host suffix (add-national-cloud-support D1).
$script:SharePointClouds = (Import-PowerShellDataFile (Join-Path $PSScriptRoot 'Clouds.psd1')).Clouds

function Get-ObjectPropertyValue {
    # Reads a property that may be missing (Set-StrictMode-safe).
    param([AllowNull()] $InputObject, [string] $Name)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) { return $InputObject[$Name] }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) { $property.Value } else { $null }
}

function Get-NormalizedSiteUrl {
    # Lowercase, no trailing slash: the key for comparing and caching sites.
    param([AllowNull()] [string] $Url)
    if (-not $Url) { return $null }
    $Url.Trim().TrimEnd('/').ToLowerInvariant()
}

function Get-SharePointCloud {
    # The cloud entry from Clouds.psd1 for https://<tenant>.<HostSuffix>/...,
    # or $null for any other URL (add-national-cloud-support D1).
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyString()] [string] $Url)

    $uri = $null
    if (-not $Url -or -not [uri]::TryCreate($Url, [UriKind]::Absolute, [ref] $uri)) { return $null }
    if ($uri.Scheme -ne 'https') { return $null }
    foreach ($cloud in $script:SharePointClouds) {
        if ($uri.Host -match "^[a-z0-9-]+\.$([regex]::Escape($cloud.HostSuffix))`$") { return $cloud }
    }
    $null
}

function Test-SharePointOnlineUrl {
    # True for a site in a supported SharePoint Online cloud (design D4,
    # add-national-cloud-support D1).
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] [AllowEmptyString()] [string] $Url)

    $null -ne (Get-SharePointCloud $Url)
}

function Assert-ImportTargetSite {
    # Fails before any authentication attempt unless the target is SharePoint Online.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Options)

    $connection = $Options.connection.connection
    $url = if ($connection) { Get-ObjectPropertyValue $connection 'Url' } else { $Options.siteUrl }
    if (-not (Test-SharePointOnlineUrl $url)) {
        $supported = ($script:SharePointClouds | ForEach-Object { "https://<tenant>.$($_.HostSuffix)/... ($($_.Name))" }) -join ', '
        throw (New-ImportError -Name 'SiteNotSupported' -Category InvalidArgument -TargetObject $url `
                -Message ("The site '$url' is not a SharePoint Online site. Only SharePoint Online " +
                "sites are supported: $supported."))
    }
}

function Get-ImportAuthenticationMethod {
    # Name of the sign-in method the options ask for (for messages and reports).
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $ConnectionOptions)
    if ($ConnectionOptions.certificateThumbprint) { return 'CertificateThumbprint' }
    if ($ConnectionOptions.certificatePath) { return 'CertificateFile' }
    if ($ConnectionOptions.deviceLogin) { return 'DeviceLogin' }
    'Interactive'
}

function Get-CurrentPnPConnection {
    # The session's current PnP connection, or $null when not signed in.
    try {
        Get-PnPConnection -ErrorAction Stop
    } catch {
        $null
    }
}

function Connect-ImportTarget {
    <#
    .SYNOPSIS
        Stage 2a: returns the connection to use (design D1): the given
        connection, the current one to the same site, a cached one, or a new
        one from the authentication options.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)

    $options = $Context.Options
    $connectionOptions = $options.connection

    if ($connectionOptions.connection) {
        $Context.AuthenticationMethod = 'ExistingConnection'
        return $connectionOptions.connection
    }

    $site = Get-NormalizedSiteUrl $options.siteUrl

    $current = Get-CurrentPnPConnection
    if ($current -and (Get-NormalizedSiteUrl (Get-ObjectPropertyValue $current 'Url')) -eq $site) {
        Write-Verbose "Using the current PnP connection to $($options.siteUrl)."
        $Context.AuthenticationMethod = 'CurrentConnection'
        return $current
    }

    if ($script:ImportConnectionCache.ContainsKey($site)) {
        Write-Verbose "Reusing the connection to $($options.siteUrl) from an earlier import in this session."
        $Context.AuthenticationMethod = 'SessionConnection'
        return $script:ImportConnectionCache[$site]
    }

    $method = Get-ImportAuthenticationMethod $connectionOptions
    if (-not $connectionOptions.clientId) {
        throw (New-ImportError -Name 'ClientIdRequired' -Category InvalidArgument -TargetObject $options.siteUrl `
                -Message ('Signing in to SharePoint Online needs the client ID of an Entra ID app registration ' +
                '(-ClientId or profile connection.clientId), or an existing connection (-Connection, or Connect-PnPOnline to the same site ' +
                'beforehand). See docs/sharepoint-connection.md.'))
    }
    if ($method -in 'CertificateThumbprint', 'CertificateFile' -and -not $connectionOptions.tenant) {
        throw (New-ImportError -Name 'TenantRequired' -Category InvalidArgument -TargetObject $options.siteUrl `
                -Message ('App-only sign-in with a certificate needs the tenant (-Tenant or profile ' +
                'connection.tenant, e.g. contoso.onmicrosoft.com).'))
    }

    $connect = @{
        Url              = $options.siteUrl
        ClientId         = $connectionOptions.clientId
        ReturnConnection = $true
        ErrorAction      = 'Stop'
    }
    if ($connectionOptions.tenant) { $connect.Tenant = $connectionOptions.tenant }
    # National clouds only: worldwide sign-ins call PnP exactly as before (D3).
    $cloud = Get-SharePointCloud $options.siteUrl
    $cloudNote = ''
    if ($cloud -and $cloud.AzureEnvironment -ne 'Production') {
        $connect.AzureEnvironment = $cloud.AzureEnvironment
        $cloudNote = ", $($cloud.Name)"
    }
    switch ($method) {
        'CertificateThumbprint' { $connect.Thumbprint = $connectionOptions.certificateThumbprint }
        'CertificateFile' {
            $connect.CertificatePath = $connectionOptions.certificatePath
            if ($connectionOptions.certificatePassword) { $connect.CertificatePassword = $connectionOptions.certificatePassword }
        }
        'DeviceLogin' { $connect.DeviceLogin = $true }
        default { $connect.Interactive = $true }
    }

    Write-Verbose "Signing in to $($options.siteUrl) ($method$cloudNote, client ID $($connectionOptions.clientId))."
    $connection = Connect-PnPOnline @connect
    $script:ImportConnectionCache[$site] = $connection
    $Context.AuthenticationMethod = $method
    $connection
}

function Test-ImportAccessDenied {
    # True when an exception (or one of its inner exceptions) means "no access".
    param([System.Exception] $Exception)
    for ($e = $Exception; $e; $e = $e.InnerException) {
        if ($e -is [System.UnauthorizedAccessException] -or
            $e.GetType().Name -match 'Unauthorized' -or
            $e.Message -match '(?i)access denied|unauthorized|\(401\)|\(403\)|forbidden') {
            return $true
        }
    }
    $false
}

function Resolve-ImportTargetList {
    <#
    .SYNOPSIS
        Finds the target list by title, server-relative URL or ID. Throws
        ListNotFound, ListIsLibrary or ListAccessDenied.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $List,
        [Parameter(Mandatory)] [AllowNull()] $Connection,
        [string] $SiteUrl
    )

    $connectionArgument = if ($Connection) { @{ Connection = $Connection } } else { @{} }
    try {
        $target = Get-PnPList -Identity $List -Includes EffectiveBasePermissions, BaseType, RootFolder @connectionArgument -ErrorAction Stop
    } catch {
        if (Test-ImportAccessDenied $_.Exception) {
            throw (New-ImportError -Name 'ListAccessDenied' -Category PermissionDenied -TargetObject $List `
                    -InnerException $_.Exception `
                    -Message "The list '$List' on $SiteUrl cannot be read with this connection's permissions.")
        }
        throw (New-ImportError -Name 'ListReadFailed' -Category ReadError -TargetObject $List -InnerException $_.Exception `
                -Message "The list '$List' on $SiteUrl could not be read: $($_.Exception.Message)")
    }

    if ($null -eq $target) {
        throw (New-ImportError -Name 'ListNotFound' -Category ObjectNotFound -TargetObject $List `
                -Message "The list '$List' was not found on $SiteUrl. Give its title, server-relative URL or ID.")
    }
    if ("$(Get-ObjectPropertyValue $target 'BaseType')" -eq 'DocumentLibrary') {
        throw (New-ImportError -Name 'ListIsLibrary' -Category InvalidArgument -TargetObject $List `
                -Message "'$List' is a document library. Document libraries are not supported in V1; choose a list.")
    }
    $target
}

function Test-ImportListPermission {
    # True when the connected identity has the permission kind on the list
    # (schema discovery design D8; edit-permission-check D3; list-export D2). Permissions
    # that were not loaded count as missing.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] $List,
        [Parameter(Mandatory)] [ValidateSet('ViewListItems', 'AddListItems', 'EditListItems')] [string] $Permission
    )

    $permissions = Get-ObjectPropertyValue $List 'EffectiveBasePermissions'
    if ($null -eq $permissions) { return $false }
    [bool] $permissions.Has([Microsoft.SharePoint.Client.PermissionKind]::$Permission)
}
