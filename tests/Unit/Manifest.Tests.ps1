BeforeDiscovery {
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $manifest = Import-PowerShellDataFile (Join-Path $repoRoot 'src/SPListImport.psd1')
    $script:requiredModules = foreach ($module in $manifest.RequiredModules) {
        @{ Name = $module.ModuleName; Version = $module.RequiredVersion }
    }
}

BeforeAll {
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:pins = Import-PowerShellDataFile (Join-Path $repoRoot 'build/dependencies.psd1')
    $script:manifestData = Import-PowerShellDataFile (Join-Path $repoRoot 'src/SPListImport.psd1')
    $script:manifestModules = $manifestData.RequiredModules
}

Describe 'Module manifest' {
    It 'pins <Name> to the version in build/dependencies.psd1' -ForEach $requiredModules {
        $pins.Keys | Should -Contain $Name
        $Version | Should -Be $pins[$Name]
    }

    It 'pins every runtime dependency (PnP.PowerShell, ImportExcel)' {
        $manifestModules.ModuleName | Should -Be @('PnP.PowerShell', 'ImportExcel')
    }

    It 'requires PowerShell 7.4.6, the oldest tested version' {
        $manifestData.PowerShellVersion | Should -Be '7.4.6'
    }
}
