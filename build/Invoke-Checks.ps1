#Requires -Version 7.4
# The real minimum is 7.4.6, checked below before any step runs;
# #Requires compares only major.minor, so it cannot express the patch level.
<#
.SYNOPSIS
    Runs the default verification checklist from CONTRIBUTING.md.

.DESCRIPTION
    Each check is skipped (and reported as skipped) only when its input does
    not exist yet. Integration tests are never run from here: they need a real
    SharePoint test list and are opt-in (see CONTRIBUTING.md).
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$minimumPowerShell = [version]'7.4.6'
if ($PSVersionTable.PSVersion -lt $minimumPowerShell) {
    Write-Host ("PowerShell $($PSVersionTable.PSVersion) is too old: SPListImport requires " +
        "$minimumPowerShell or later. Update PowerShell and run the checks again.") -ForegroundColor Red
    exit 1
}

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
$failed = @()

# Use the repo-local pinned modules, also outside the Nix dev shell.
$modulesPath = Join-Path $repoRoot '.modules'
if (($env:PSModulePath -split [IO.Path]::PathSeparator) -notcontains $modulesPath) {
    $env:PSModulePath = $modulesPath + [IO.Path]::PathSeparator + $env:PSModulePath
}

function Invoke-Check([string] $Name, [scriptblock] $Body) {
    Write-Host "== $Name" -ForegroundColor Cyan
    try {
        $ok = & $Body
        if ($ok -eq $false) { $script:failed += $Name }
    } catch {
        Write-Host $_ -ForegroundColor Red
        $script:failed += $Name
    }
}

try {
    Invoke-Check 'Pinned modules present' {
        & (Join-Path $PSScriptRoot 'Install-Dependencies.ps1') -Check | Out-Host
        $LASTEXITCODE -eq 0
    }

    Invoke-Check 'PSScriptAnalyzer' {
        $paths = @('src', 'build') | Where-Object { Test-Path $_ }
        $issues = $paths | ForEach-Object {
            Invoke-ScriptAnalyzer -Path $_ -Recurse -Settings (Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1')
        }
        $issues | Format-Table -AutoSize | Out-Host
        @($issues).Count -eq 0
    }

    Invoke-Check 'Pester unit tests' {
        if (-not (Get-ChildItem tests/Unit -Filter *.Tests.ps1 -Recurse -ErrorAction SilentlyContinue)) {
            Write-Host 'skipped: no unit tests yet'
            return $true
        }
        $result = Invoke-Pester -Path tests/Unit -Output Detailed -PassThru
        $result | Out-Null
        $result.FailedCount -eq 0
    }

    Invoke-Check 'Import profiles (schema and rules)' {
        # Separate process: loads the module without touching this session.
        $pwsh = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        & $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Test-ImportProfiles.ps1') | Out-Host
        $LASTEXITCODE -eq 0
    }

    Invoke-Check 'OpenSpec validate --all --strict' {
        npx --no-install openspec validate --all --strict | Out-Host
        $LASTEXITCODE -eq 0
    }

    Invoke-Check 'git diff --check (whitespace)' {
        git diff --check HEAD | Out-Host
        $LASTEXITCODE -eq 0
    }
} finally {
    Pop-Location
}

if ($failed.Count -gt 0) {
    Write-Host "FAILED: $($failed -join ', ')" -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed.' -ForegroundColor Green
