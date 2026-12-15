BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
}

Describe 'SPListImport module' {
    It 'exports Import-SPListData and Export-SPListData as its only commands' {
        @((Get-Command -Module SPListImport).Name | Sort-Object) | Should -Be @('Export-SPListData', 'Import-SPListData')
    }

    It 'does not export stage functions' {
        Get-Command -Module SPListImport -Name 'Invoke-ImportEngine' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Get-Command -Module SPListImport -Name 'Read-ImportSource' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'has the stage folders <_>' -ForEach @('Core', 'Sources', 'Converters', 'SharePoint', 'Reporting', 'Export') {
        Join-Path $RepoRoot 'src' $_ | Should -Exist
    }
}
