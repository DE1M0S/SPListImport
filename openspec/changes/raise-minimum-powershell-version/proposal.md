# Proposal

## Why

SPListImport says it supports PowerShell 7.4 or later, but only 7.4.6 and
later are tested. The import-profile validator uses the JsonSchema.Net library
that ships inside PowerShell, and the shipped version changes within 7.4:
7.4.0 bundles 5.2.6, 7.4.1–7.4.5 bundle 5.2.7, and 7.4.6 and later bundle
7.0.4 (the JsonSchema.Net spike, 2026-12-11). Nothing tests the 5.2.x API,
which is a different major version. Since 2026-12-11 the CI job `oldest-pwsh`
runs the unit tests and the profile check on 7.4.6. Today a user on 7.4.0–7.4.5
can load the module and may get wrong or confusing profile errors. Raising the
minimum to 7.4.6 makes the stated support match what is tested.

## What Changes

- **BREAKING (runtime support):** the module requires PowerShell 7.4.6 or
  later. On an older version, loading the module fails with PowerShell's
  standard message naming the installed version and the required one, before
  any import code runs.
- The verification script (`build/Invoke-Checks.ps1`) stops at once with a
  clear message on PowerShell older than 7.4.6, instead of failing hundreds
  of tests.
- README, CONTRIBUTING and AGENTS state 7.4.6 as the minimum.
- Out of scope:
  - A fallback validator for older versions, such as `Test-Json`, which
    reports only the first error. TODO.md weighed this and recommended
    against it.
  - Raising the minimum to 7.6.
  - Any change to pinned module versions. PnP.PowerShell 3.5.0 itself
    allows 7.4.0.
  - `build/Install-Dependencies.ps1`. It only installs modules and works on
    any 7.4.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `import-command`: new requirement "Supported PowerShell versions". The
  module states and enforces the minimum PowerShell version it is tested on.

Historical requirement: req-de.md §2.1 (primary technology: PowerShell 7 with
PnP.PowerShell). The pin to a patch release is new. req-de.md named no patch
version.

## Impact

- Code:
  - `src/SPListImport.psd1`: `PowerShellVersion` becomes `7.4.6`.
  - `build/Invoke-Checks.ps1`: an explicit version check.
  - `#Requires -Version 7.4` lines: a comment explains why they cannot carry
    the patch number.
- Tests: a unit test pins the manifest's minimum version. CI `oldest-pwsh`
  keeps proving that 7.4.6 loads and passes.
- Docs: README "Requirements", CONTRIBUTING setup, AGENTS tech-stack table.
- Users on PowerShell 7.4.0–7.4.5 must update PowerShell. 7.4 is an LTS
  line and its patch updates are free.
- V1 safety guarantees (insert-only, dry run by default, validation first):
  no impact. An older PowerShell is now refused before anything is read or
  connected.
