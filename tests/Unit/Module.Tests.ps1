BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
}

Describe 'SPListImport module' {
    It 'exports Import-SPListData as its only command' {
        (Get-Command -Module SPListImport).Name | Should -Be @('Import-SPListData')
    }

    It 'does not export stage functions' {
        Get-Command -Module SPListImport -Name 'Invoke-ImportEngine' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Get-Command -Module SPListImport -Name 'Read-ImportSource' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'has the stage folders <_>' -ForEach @('Core', 'Sources', 'Converters', 'SharePoint', 'Reporting') {
        Join-Path $RepoRoot 'src' $_ | Should -Exist
    }
}
