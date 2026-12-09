# Pester helper: mocks the PnP.PowerShell cmdlets SPListImport uses, so unit
# tests never reach SharePoint or the network. Every mocked call is recorded.
#
# Usage, inside BeforeAll/BeforeEach/It:
#   Register-PnPMock                      # mocks inside the SPListImport module
#   Register-PnPMock -Field $fields       # Get-PnPField returns $fields
#   Get-PnPMockCall -Command Add-PnPListItem
#   Clear-PnPMockCall

$script:Calls = [System.Collections.Generic.List[object]]::new()
$script:NextItemId = 1

function New-PnPMockConnection {
    <#
    .SYNOPSIS
        Returns a real but uninitialized PnPConnection object. It satisfies
        [PnPConnection] parameter types and cannot reach any server.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param()
    [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Base.PnPConnection])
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
        Mocks Connect-PnPOnline, Get-PnPList, Get-PnPField and Add-PnPListItem
        and records every call. Must be called inside a Pester block.
    #>
    [CmdletBinding()]
    param(
        # Module whose calls are mocked. Empty: mock in the calling test scope.
        [string] $ModuleName = 'SPListImport',

        # Field objects that Get-PnPField returns.
        [object[]] $Field = @(),

        # Title of the list that Get-PnPList returns.
        [string] $ListTitle = 'Projects'
    )

    Clear-PnPMockCall
    $moduleArgument = if ($ModuleName) { @{ ModuleName = $ModuleName } } else { @{} }

    Mock @moduleArgument Connect-PnPOnline {
        Add-PnPMockCall -Command 'Connect-PnPOnline' -Parameter $PesterBoundParameters
        New-PnPMockConnection
    }

    $listTitle = $ListTitle
    Mock @moduleArgument Get-PnPList {
        Add-PnPMockCall -Command 'Get-PnPList' -Parameter $PesterBoundParameters
        [pscustomobject]@{ Title = $listTitle; Id = [guid]::Empty }
    }.GetNewClosure()

    $fields = $Field
    Mock @moduleArgument Get-PnPField {
        Add-PnPMockCall -Command 'Get-PnPField' -Parameter $PesterBoundParameters
        $fields
    }.GetNewClosure()

    Mock @moduleArgument Add-PnPListItem {
        Add-PnPMockCall -Command 'Add-PnPListItem' -Parameter $PesterBoundParameters
        [pscustomobject]@{ Id = Get-PnPMockNextItemId }
    }
}

Export-ModuleMember -Function New-PnPMockConnection, Add-PnPMockCall, Get-PnPMockCall, Clear-PnPMockCall,
    Get-PnPMockNextItemId, Register-PnPMock
