BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
}

Describe 'PnPMocks test helper' {
    BeforeEach {
        Register-PnPMock -Field @([pscustomobject]@{ InternalName = 'Title'; TypeAsString = 'Text' })
    }

    It 'replaces the PnP cmdlets inside SPListImport and records each call without network access' {
        $elapsed = Measure-Command {
            $script:result = InModuleScope SPListImport {
                $connection = Connect-PnPOnline -Url 'https://contoso.sharepoint.com/sites/Projects' -Interactive -ReturnConnection
                @{
                    Connection = $connection
                    List       = Get-PnPList -Identity 'Projects' -Connection $connection
                    Fields     = @(Get-PnPField -List 'Projects' -Connection $connection)
                    Item       = Add-PnPListItem -List 'Projects' -Values @{ Title = 'A' } -Connection $connection
                }
            }
        }

        $result.Connection | Should -BeOfType ([PnP.PowerShell.Commands.Base.PnPConnection])
        $result.List.Title | Should -Be 'Projects'
        $result.Fields.InternalName | Should -Be 'Title'
        $result.Item.Id | Should -Be 1
        (Get-PnPMockCall).Command | Should -Be @('Connect-PnPOnline', 'Get-PnPList', 'Get-PnPField', 'Add-PnPListItem')
        (Get-PnPMockCall -Command 'Add-PnPListItem').Parameters['Values'].Title | Should -Be 'A'

        # The real Connect-PnPOnline -Interactive would open a browser sign-in
        # against login.microsoftonline.com; the mock returns at once.
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 1 -Exactly
        $elapsed.TotalSeconds | Should -BeLessThan 5
    }

    It 'returns a connection object that is not connected to any site' {
        $connection = New-PnPMockConnection
        $connection.Url | Should -BeNullOrEmpty
        (New-PnPMockConnection -Url 'https://contoso.sharepoint.com/sites/pmo').Url | Should -Be 'https://contoso.sharepoint.com/sites/pmo'
    }
}
