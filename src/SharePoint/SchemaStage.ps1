# Schema discovery stage: connect, then read the target list schema.
#
# Connect-ImportTarget is minimal; authentication options are completed by
# add-sharepoint-connection-and-schema-discovery, which also implements
# Get-ImportTargetSchema.

function Connect-ImportTarget {
    # Stage 2a: use the given connection or open a new one.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    $connectionOptions = $Context.Options.connection
    if ($connectionOptions.connection) {
        return $connectionOptions.connection
    }

    $connect = @{
        Url              = $Context.Options.siteUrl
        ReturnConnection = $true
        ErrorAction      = 'Stop'
    }
    if ($connectionOptions.clientId) { $connect.ClientId = $connectionOptions.clientId }
    if ($connectionOptions.tenant) { $connect.Tenant = $connectionOptions.tenant }
    if ($connectionOptions.certificatePath) { $connect.CertificatePath = $connectionOptions.certificatePath }
    if ($connectionOptions.certificatePassword) { $connect.CertificatePassword = $connectionOptions.certificatePassword }
    if ($connectionOptions.certificateThumbprint) { $connect.Thumbprint = $connectionOptions.certificateThumbprint }
    if ($connectionOptions.deviceLogin) {
        $connect.DeviceLogin = $true
    } elseif (-not $connectionOptions.certificatePath -and -not $connectionOptions.certificateThumbprint) {
        $connect.Interactive = $true
    }

    Connect-PnPOnline @connect
}

function Get-ImportTargetSchema {
    # Stage 2b: read the list's fields and their writability.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.listName `
            -Message 'Schema discovery is not implemented yet (change add-sharepoint-connection-and-schema-discovery).')
}
