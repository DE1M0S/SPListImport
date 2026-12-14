BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:manifestPath = Join-Path $repoRoot 'src/SPListImport.psd1'

    function Invoke-Assert {
        param([version] $PowerShellVersion = '7.6.0')
        & (Get-Module SPListImport) {
            param($Path, $Version) Assert-ImportModuleDependency -ManifestPath $Path -PowerShellVersion $Version
        } $script:manifestPath $PowerShellVersion
    }
}

Describe 'Loading without the manifest (module dependencies)' {
    It 'does nothing when the pinned modules are already loaded' {
        Mock -ModuleName SPListImport Import-Module {}
        Invoke-Assert
        Should -Invoke -ModuleName SPListImport Import-Module -Times 0 -Exactly
    }

    It 'loads a pinned module that is not loaded' {
        Mock -ModuleName SPListImport Get-Module { if ($Name -ne 'ImportExcel') { [pscustomobject]@{ Name = $Name; Version = [version] '3.5.0' } } }
        Mock -ModuleName SPListImport Import-Module {}
        Invoke-Assert
        Should -Invoke -ModuleName SPListImport Import-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'ImportExcel' -and "$RequiredVersion" -eq '7.8.10' -and $Global
        }
    }

    It 'names the module and how to install it when it cannot be loaded' {
        Mock -ModuleName SPListImport Get-Module { if ($Name -ne 'ImportExcel') { [pscustomobject]@{ Name = $Name; Version = [version] '3.5.0' } } }
        Mock -ModuleName SPListImport Import-Module { throw 'The specified module was not loaded.' }
        { Invoke-Assert } | Should -Throw -ErrorId 'SPListImport.DependencyMissing' `
            -ExpectedMessage "*needs the module ImportExcel 7.8.10*Install-Module ImportExcel -RequiredVersion 7.8.10*Install-Dependencies.ps1*"
    }

    It 'stops when another version of a pinned module is already loaded' {
        Mock -ModuleName SPListImport Get-Module {
            if ($Name -eq 'PnP.PowerShell') { [pscustomobject]@{ Name = $Name; Version = [version] '3.1.0' } }
            else { [pscustomobject]@{ Name = $Name; Version = [version] '7.8.10' } }
        }
        Mock -ModuleName SPListImport Import-Module {}
        { Invoke-Assert } | Should -Throw -ErrorId 'SPListImport.DependencyVersionConflict' `
            -ExpectedMessage '*needs PnP.PowerShell 3.5.0, but PnP.PowerShell 3.1.0 is already loaded*new PowerShell session*SPListImport.psd1*'
        Should -Invoke -ModuleName SPListImport Import-Module -Times 0 -Exactly
    }

    It 'names both versions on an older PowerShell' {
        { Invoke-Assert -PowerShellVersion '7.4.5' } | Should -Throw -ErrorId 'SPListImport.PowerShellVersionNotSupported' `
            -ExpectedMessage '*requires PowerShell 7.4.6 or later; this is PowerShell 7.4.5.'
    }

    It 'loads ImportExcel when the module script is imported directly in a new session' {
        $script = @"
`$WarningPreference = 'SilentlyContinue'
`$env:PSModulePath = '$(Join-Path $repoRoot '.modules')' + [IO.Path]::PathSeparator + `$env:PSModulePath
Import-Module '$(Join-Path $repoRoot 'src/SPListImport.psm1')' -ErrorAction Stop
(Get-Module ImportExcel).Version.ToString()
[bool] ('OfficeOpenXml.ExcelPackage' -as [type])
"@
        $output = & (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -Command $script 2>&1
        $LASTEXITCODE | Should -Be 0
        @($output | ForEach-Object { "$_" }) | Should -Be @('7.8.10', 'True')
    }
}
