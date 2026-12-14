# Module dependencies when the module is loaded without its manifest.
#
# Import-Module ...\src\SPListImport.psm1 loads the script module directly.
# PowerShell then checks neither the manifest's PowerShellVersion nor its
# RequiredModules, so ImportExcel (EPPlus) or PnP.PowerShell may be missing,
# and the run fails later with "Unable to find type [OfficeOpenXml...]".
# Assert-ImportModuleDependency repeats both checks and loads the pinned
# modules. When the manifest was used, everything is already loaded and it
# does nothing.

function Assert-ImportModuleDependency {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $ManifestPath,
        [version] $PowerShellVersion = $PSVersionTable.PSVersion
    )
    $manifest = Import-PowerShellDataFile -LiteralPath $ManifestPath
    $required = [version] $manifest.PowerShellVersion
    if ($PowerShellVersion -lt $required) {
        throw (New-ImportError -Name 'PowerShellVersionNotSupported' -Category NotInstalled `
                -Message "SPListImport requires PowerShell $required or later; this is PowerShell $PowerShellVersion.")
    }

    foreach ($dependency in @($manifest.RequiredModules)) {
        $name = $dependency.ModuleName
        $version = [version] $dependency.RequiredVersion
        $loaded = @(Get-Module -Name $name -All)
        if ($loaded | Where-Object Version -EQ $version) { continue }
        if ($loaded.Count -gt 0) {
            $versions = ($loaded.Version | Sort-Object -Unique) -join ', '
            throw (New-ImportError -Name 'DependencyVersionConflict' -Category ResourceExists `
                    -Message ("SPListImport needs $name $version, but $name $versions is already loaded in this session. " +
                        "Start a new PowerShell session and import only SPListImport (Import-Module <repository>\src\SPListImport.psd1); it loads $name $version itself."))
        }
        Write-Verbose "SPListImport was loaded without its manifest: loading $name $version."
        try {
            Import-Module -Name $name -RequiredVersion $version -Global -ErrorAction Stop -Verbose:$false
        } catch {
            throw (New-ImportError -Name 'DependencyMissing' -Category NotInstalled -InnerException $_.Exception `
                    -Message ("SPListImport needs the module $name $version, which could not be loaded: $($_.Exception.Message) " +
                        "Install it with 'Install-Module $name -RequiredVersion $version -Scope CurrentUser', or run ./build/Install-Dependencies.ps1."))
        }
    }
}
