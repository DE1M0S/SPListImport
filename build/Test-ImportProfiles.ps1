#Requires -Version 7.4
# The real minimum is 7.4.6, enforced by the module manifest this script imports;
# #Requires compares only major.minor, so it cannot express the patch level.
<#
.SYNOPSIS
    Validates import profiles with the tool's own validator (add-import-profiles D7).

.DESCRIPTION
    profiles/*.json and tests/Fixtures/profiles/valid/*.json must be valid.
    Every file in tests/Fixtures/profiles/invalid/ must be rejected.
    Exit code 0 when all expectations hold, 1 otherwise.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

$modulesPath = Join-Path $repoRoot '.modules'
if (($env:PSModulePath -split [IO.Path]::PathSeparator) -notcontains $modulesPath) {
    $env:PSModulePath = $modulesPath + [IO.Path]::PathSeparator + $env:PSModulePath
}

# ImportExcel warns about a missing libgdiplus on Linux (only needed for
# autosizing); the warning comes from its module scope, so silence it globally.
$savedWarningPreference = $global:WarningPreference
$global:WarningPreference = 'SilentlyContinue'
try {
    $module = Import-Module (Join-Path $repoRoot 'src/SPListImport.psd1') -Force -PassThru
} finally {
    $global:WarningPreference = $savedWarningPreference
}

$mustPass = @(
    Get-ChildItem (Join-Path $repoRoot 'profiles') -Filter *.json -File -ErrorAction SilentlyContinue
    Get-ChildItem (Join-Path $repoRoot 'tests/Fixtures/profiles/valid') -Filter *.json -File -ErrorAction SilentlyContinue
)
$mustFail = @(Get-ChildItem (Join-Path $repoRoot 'tests/Fixtures/profiles/invalid') -Filter *.json -File -ErrorAction SilentlyContinue)

if ($mustPass.Count + $mustFail.Count -eq 0) {
    Write-Host 'skipped: no profile files'
    exit 0
}

$ok = $true
foreach ($file in $mustPass) {
    $relative = [IO.Path]::GetRelativePath($repoRoot, $file.FullName)
    $errors = @(& $module { param($P) Test-ImportProfile -Path $P } $file.FullName)
    if ($errors.Count -eq 0) {
        Write-Host "valid    $relative"
    } else {
        $ok = $false
        Write-Host "INVALID  $relative (expected valid)" -ForegroundColor Red
        $errors | ForEach-Object { Write-Host "  $($_.Pointer): $($_.Message)" -ForegroundColor Red }
    }
}
foreach ($file in $mustFail) {
    $relative = [IO.Path]::GetRelativePath($repoRoot, $file.FullName)
    $errors = @(& $module { param($P) Test-ImportProfile -Path $P } $file.FullName)
    if ($errors.Count -gt 0) {
        Write-Host "rejected $relative"
    } else {
        $ok = $false
        Write-Host "ACCEPTED $relative (expected rejection)" -ForegroundColor Red
    }
}

if ($ok) { exit 0 } else { exit 1 }
