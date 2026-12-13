# Pester helper: mocks the PnP.PowerShell cmdlets SPListImport uses, so unit
# tests never reach SharePoint or the network. Every mocked call is recorded.
#
# Usage, inside BeforeAll/BeforeEach/It:
#   Register-PnPMock                      # mocks inside the SPListImport module
#   Register-PnPMock -Field $fields       # Get-PnPField returns $fields
#   Register-PnPMock -CurrentConnection (New-PnPMockConnection -Url $url)
#   New-PnPMockField -InternalName Status -Type Choice -SchemaXml '<Field ...>'
#   Get-PnPMockCall -Command Add-PnPListItem
#   Clear-PnPMockCall

$script:Calls = [System.Collections.Generic.List[object]]::new()
$script:NextItemId = 1

# What the mocks return. Mock bodies read it with Get-PnPMockState: closures
# (GetNewClosure) would hide $PesterBoundParameters from the mock body.
$script:State = @{}

function Get-PnPMockState {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Name)
    $script:State[$Name]
}

function New-PnPMockConnection {
    <#
    .SYNOPSIS
        Returns a real but uninitialized PnPConnection object. It satisfies
        [PnPConnection] parameter types and cannot reach any server.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param(
        # Site URL the connection claims to point to.
        [string] $Url
    )
    $connection = [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Base.PnPConnection])
    # Url has a non-public setter; set it through reflection.
    if ($Url) { [PnP.PowerShell.Commands.Base.PnPConnection].GetProperty('Url').SetValue($connection, $Url) }
    $connection
}

function New-PnPMockPermission {
    <#
    .SYNOPSIS
        Returns a real CSOM BasePermissions object with the given permission kinds.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([string[]] $Kind = @('ViewListItems', 'AddListItems', 'EditListItems'))
    $permissions = [Microsoft.SharePoint.Client.BasePermissions]::new()
    foreach ($name in $Kind) { $permissions.Set([Microsoft.SharePoint.Client.PermissionKind]::$name) }
    $permissions
}

function New-PnPMockField {
    <#
    .SYNOPSIS
        Returns a field object with the properties schema discovery reads.
        Type-specific details go into -SchemaXml, as on a real field.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param(
        [Parameter(Mandatory)] [string] $InternalName,
        [Parameter(Mandatory)] [string] $Type,
        [string] $Title = $InternalName,
        [switch] $Required,
        [switch] $ReadOnly,
        [switch] $Hidden,
        [switch] $EnforceUniqueValues,
        [switch] $Indexed,
        [string] $DefaultValue,
        [string] $SchemaXml
    )
    if (-not $SchemaXml) { $SchemaXml = "<Field Type=`"$Type`" Name=`"$InternalName`" DisplayName=`"$Title`" />" }
    [pscustomobject]@{
        Title               = $Title
        InternalName        = $InternalName
        TypeAsString        = $Type
        Required            = [bool] $Required
        ReadOnlyField       = [bool] $ReadOnly
        Hidden              = [bool] $Hidden
        DefaultValue        = if ($DefaultValue) { $DefaultValue } else { $null }
        EnforceUniqueValues = [bool] $EnforceUniqueValues
        Indexed             = [bool] $Indexed
        SchemaXml           = $SchemaXml
    }
}

function Add-PnPMockCall {
    # Called from the mock bodies. Exported so mocks in any scope can reach it.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Command,
        [System.Collections.IDictionary] $Parameter = @{}
    )
    $copy = @{}
    foreach ($key in $Parameter.Keys) { $copy[$key] = $Parameter[$key] }
    $script:Calls.Add([pscustomobject]@{ Command = $Command; Parameters = $copy })
}

function Get-PnPMockCall {
    [CmdletBinding()]
    param([string] $Command)
    $script:Calls | Where-Object { -not $Command -or $_.Command -eq $Command }
}

function Clear-PnPMockCall {
    [CmdletBinding()]
    param()
    $script:Calls.Clear()
    $script:NextItemId = 1
}

function Get-PnPMockNextItemId {
    [CmdletBinding()]
    param()
    $script:NextItemId++
    $script:NextItemId - 1
}

function Register-PnPMock {
    <#
    .SYNOPSIS
        Mocks the PnP cmdlets SPListImport reads with (Connect-PnPOnline,
        Get-PnPConnection, Get-PnPList, Get-PnPField, Get-PnPWeb) and writes
        with (Add-PnPListItem), plus the schema-changing cmdlets it must never
        call. Records every call. Must be called inside a Pester block.
    #>
    [CmdletBinding()]
    param(
        # Module whose calls are mocked. Empty: mock in the calling test scope.
        [string] $ModuleName = 'SPListImport',

        # Field objects that Get-PnPField returns.
        [object[]] $Field = @(),

        # Title of the list that Get-PnPList returns.
        [string] $ListTitle = 'Projects',

        # Object Get-PnPList returns instead of the default list. Use
        # -NoList for "not found".
        [object] $List,
        [switch] $NoList,

        # Permission kinds of the signed-in identity on the list (default:
        # what SharePoint's Contribute level gives for items).
        [string[]] $Permission = @('ViewListItems', 'AddListItems', 'EditListItems'),

        # Get-PnPConnection's result; without it, "not signed in".
        [object] $CurrentConnection,

        # Site time zone (RegionalSettings.TimeZone): SharePoint ID, description, bias in minutes.
        [int] $TimeZoneId = 4,
        [string] $TimeZoneDescription = '(UTC+01:00) Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna',
        [int] $TimeZoneBias = -60
    )

    Clear-PnPMockCall
    $moduleArgument = if ($ModuleName) { @{ ModuleName = $ModuleName } } else { @{} }

    Mock @moduleArgument Connect-PnPOnline {
        Add-PnPMockCall -Command 'Connect-PnPOnline' -Parameter $PesterBoundParameters
        New-PnPMockConnection -Url $PesterBoundParameters['Url']
    }

    $script:State.CurrentConnection = $CurrentConnection
    Mock @moduleArgument Get-PnPConnection {
        Add-PnPMockCall -Command 'Get-PnPConnection' -Parameter $PesterBoundParameters
        $current = Get-PnPMockState -Name CurrentConnection
        if ($current) { return $current }
        throw [System.InvalidOperationException]::new('You are not signed in. Please use Connect-PnPOnline to connect.')
    }

    $script:State.List = if ($NoList) { $null } elseif ($List) { $List } else {
        [pscustomobject]@{
            Title                    = $ListTitle
            Id                       = [guid]'3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'
            BaseType                 = 'GenericList'
            EffectiveBasePermissions = New-PnPMockPermission -Kind $Permission
        }
    }
    Mock @moduleArgument Get-PnPList {
        Add-PnPMockCall -Command 'Get-PnPList' -Parameter $PesterBoundParameters
        Get-PnPMockState -Name List
    }

    $script:State.Web = [pscustomobject]@{
        Title            = 'PMO'
        RegionalSettings = [pscustomobject]@{
            TimeZone = [pscustomobject]@{
                Id          = $TimeZoneId
                Description = $TimeZoneDescription
                Information = [pscustomobject]@{ Bias = $TimeZoneBias }
            }
        }
    }
    Mock @moduleArgument Get-PnPWeb {
        Add-PnPMockCall -Command 'Get-PnPWeb' -Parameter $PesterBoundParameters
        Get-PnPMockState -Name Web
    }

    # Schema-changing cmdlets: the importer must never call them. The body is
    # built with the name in it (closures would hide $PesterBoundParameters).
    foreach ($command in 'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'Set-PnPList',
        'Add-PnPContentType', 'Add-PnPContentTypeToList', 'Add-PnPView', 'Set-PnPView') {
        $body = [scriptblock]::Create("Add-PnPMockCall -Command '$command' -Parameter `$PesterBoundParameters")
        Mock @moduleArgument $command $body
    }

    $script:State.Fields = $Field
    Mock @moduleArgument Get-PnPField {
        Add-PnPMockCall -Command 'Get-PnPField' -Parameter $PesterBoundParameters
        Get-PnPMockState -Name Fields
    }

    Mock @moduleArgument Add-PnPListItem {
        Add-PnPMockCall -Command 'Add-PnPListItem' -Parameter $PesterBoundParameters
        [pscustomobject]@{ Id = Get-PnPMockNextItemId }
    }
}

Export-ModuleMember -Function Get-PnPMockState, New-PnPMockConnection, New-PnPMockPermission, New-PnPMockField, Add-PnPMockCall, Get-PnPMockCall, Clear-PnPMockCall,
    Get-PnPMockNextItemId, Register-PnPMock
