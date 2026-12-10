# Dot-source from a test file's BeforeAll:
#   . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
# Puts the repo-local pinned modules first on PSModulePath (works with or
# without the Nix dev shell) and imports SPListImport and the PnP mocks fresh.

$script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$modulesPath = Join-Path $script:RepoRoot '.modules'
$separator = [System.IO.Path]::PathSeparator
if (($env:PSModulePath -split $separator) -notcontains $modulesPath) {
    $env:PSModulePath = $modulesPath + $separator + $env:PSModulePath
}

# ImportExcel warns about a missing libgdiplus on Linux (autosize only).
$savedWarningPreference = $global:WarningPreference
try {
    $global:WarningPreference = 'SilentlyContinue'
    Import-Module ImportExcel -RequiredVersion 7.8.10
} finally {
    $global:WarningPreference = $savedWarningPreference
}
Import-Module (Join-Path $script:RepoRoot 'src/SPListImport.psd1') -Force
Import-Module (Join-Path $PSScriptRoot 'PnPMocks.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'XlsxFixture.psm1') -Force
$script:FixtureRoot = Join-Path $script:RepoRoot 'tests/Fixtures'

# Report files of test runs go to the test drive, never into the repository
# (Import-SPListData writes to ./reports by default). Tests that check the
# default remove this entry for their run.
if ($TestDrive) {
    $global:PSDefaultParameterValues['Import-SPListData:ReportDirectory'] = Join-Path $TestDrive 'reports'
}
