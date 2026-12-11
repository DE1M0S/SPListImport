#Requires -Version 7.4
# Installing works on any 7.4. The module itself needs 7.4.6 (its manifest);
# #Requires compares only major.minor, so it cannot express the patch level.
<#
.SYNOPSIS
    Installs the pinned PowerShell modules from build/dependencies.psd1 into
    the repo-local .modules/ directory.

.DESCRIPTION
    Exact versions only; nothing is installed into the user or system scope.
    The Nix dev shell (flake.nix) prepends .modules/ to PSModulePath. Outside
    Nix, run this script and then:
        $env:PSModulePath = "$PWD/.modules$([IO.Path]::PathSeparator)$env:PSModulePath"

.PARAMETER Check
    Only report missing or mismatched modules; exit 1 if any. Installs nothing.
#>
[CmdletBinding()]
param(
    [switch] $Check
)

$ErrorActionPreference = 'Stop'
$repoRoot   = Split-Path -Parent $PSScriptRoot
$moduleDir  = Join-Path $repoRoot '.modules'
$pins       = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'dependencies.psd1')
$missing    = @()

foreach ($name in $pins.Keys | Sort-Object) {
    $version = $pins[$name]
    $target  = Join-Path $moduleDir $name $version
    if (Test-Path $target) {
        Write-Host "ok       $name $version"
        continue
    }
    if ($Check) {
        Write-Host "MISSING  $name $version"
        $missing += $name
        continue
    }
    Write-Host "install  $name $version"
    New-Item -ItemType Directory -Force -Path $moduleDir | Out-Null
    Save-PSResource -Name $name -Version "[$version]" -Repository PSGallery `
        -Path $moduleDir -TrustRepository -SkipDependencyCheck:$false
}

if ($Check -and $missing.Count -gt 0) { exit 1 }
exit 0
