# Tasks

## 1. Enforce the minimum

- [x] 1.1 Set `PowerShellVersion = '7.4.6'` in `src/SPListImport.psd1`; verify `Test-ModuleManifest ./src/SPListImport.psd1` succeeds and the module imports on the dev shell's pwsh
- [x] 1.2 Add a Pester unit test that reads the manifest with `Import-PowerShellDataFile` and asserts `PowerShellVersion` is `7.4.6`; verify it passes, and fails when the value is changed back to `7.4`
- [x] 1.3 Add the version check to `build/Invoke-Checks.ps1` (D3): before any step, compare `$PSVersionTable.PSVersion` with `[version]'7.4.6'`, write one error naming both versions and exit 1; verify by temporarily raising the threshold above the dev shell's version and seeing the message and exit code 1, then restore it
- [x] 1.4 Add the D2 comment next to every `#Requires -Version 7.4` line (`src/SPListImport.psm1`, `build/Invoke-Checks.ps1`, `build/Test-ImportProfiles.ps1`, `build/Install-Dependencies.ps1`); verify with `grep -rn "#Requires -Version" src build` that each has it

## 2. Documentation

- [x] 2.1 README "Requirements": state PowerShell 7.4.6 or later as the minimum, name the module's error on an older version, and add a troubleshooting row for it; verify that no "7.4 or later" wording remains (`grep -n "7\.4" README.md`)
- [x] 2.2 CONTRIBUTING setup (≥ 7.4.6) and the AGENTS tech-stack row ("code targets ≥ 7.4.6"); verify with `grep -rn "7\.4\b" AGENTS.md CONTRIBUTING.md` that only intended mentions remain

## 3. Verify and record

- [x] 3.1 Run `pwsh ./build/Invoke-Checks.ps1` and confirm all checks pass; confirm the CI jobs `checks` and `oldest-pwsh` (7.4.6) pass on the pull request
- [x] 3.2 Update TODO.md: move the "Raise the minimum PowerShell version" item to Done with a one-line summary
