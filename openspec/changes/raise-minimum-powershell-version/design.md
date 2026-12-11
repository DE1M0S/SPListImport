# Design

## Context

See proposal.md - Why. The minimum version is stated in four places:

- the module manifest, `src/SPListImport.psd1` (`PowerShellVersion = '7.4'`);
- `#Requires -Version 7.4` in `src/SPListImport.psm1`, `build/Invoke-Checks.ps1`,
  `build/Test-ImportProfiles.ps1` and `build/Install-Dependencies.ps1`;
- the docs (README, CONTRIBUTING, AGENTS).

All in-repo loads of the module go through the manifest:

- the unit-test helpers and `build/Test-ImportProfiles.ps1` import
  `src/SPListImport.psd1`;
- users load the module by name, which resolves to the manifest.

Observed on pwsh 7.6.9 while planning:

- `#Requires -Version 7.6.99` does **not** stop a script. `#Requires`
  compares only major and minor.
- A manifest with `PowerShellVersion = '7.6.99'` makes `Import-Module` fail:
  "The version of PowerShell on this computer is '7.6.9'. The module … requires
  a minimum PowerShell version of '7.6.99' to run."

## Goals / Non-Goals

**Goals:**
- One enforced minimum, 7.4.6, at the point where users load the module.
- Contributors on an old PowerShell get one clear message from the checks.

**Non-Goals:**
- Supporting JsonSchema.Net 5.2.x.
- Guarding someone who dot-sources or imports `SPListImport.psm1` directly,
  bypassing the manifest. That is not a supported way to load the module.

## Decisions

### D1: The manifest is the gate

Set `PowerShellVersion = '7.4.6'` in `src/SPListImport.psd1`. PowerShell
checks it before running any module code and produces the message the spec
requires. Its wording is PowerShell's own, so we do not maintain it.

*Alternative:* a hand-written check at the top of the `.psm1`. It is
redundant for every supported load path and needs its own message. Rejected.

### D2: `#Requires` lines stay at 7.4, with a comment

`#Requires` cannot express a patch number (see Context). Writing
`#Requires -Version 7.4.6` would look enforced but would let 7.4.0 through.
Each line keeps `7.4` and gets a one-line comment that the real minimum
is 7.4.6 and is enforced by the manifest, or, in the checks, by D3.

*Alternative:* remove the lines. They still usefully reject PowerShell 5.1
and 7.0–7.3 with a clear message. Kept.

### D3: Invoke-Checks checks the version itself

`build/Invoke-Checks.ps1` compares `$PSVersionTable.PSVersion` with
`[version]'7.4.6'` before any step runs. On an older version it writes one
error naming both versions and exits with 1. Without this, every test that
imports the module would fail with the same manifest error.

`build/Test-ImportProfiles.ps1` needs no extra check. It imports the
manifest, so D1 already stops it with a clear message.

### D4: How it is verified

- A unit test reads the manifest (`Import-PowerShellDataFile`) and asserts
  `PowerShellVersion -eq '7.4.6'`. The value cannot then drift from the docs
  unnoticed.
- CI `oldest-pwsh` already loads the module and runs all unit tests and the
  profile check on exactly 7.4.6. That proves the minimum is not set too
  high.
- The refusal on 7.4.5 is PowerShell's own manifest behavior. It was
  observed with a higher version number while planning. We do not add a CI
  job on 7.4.5 only to watch it fail.

## Risks / Trade-offs

- [A user has a pinned 7.4.0–7.4.5 install] → The error names both versions.
  The README says to update within the free 7.4 LTS line.
- [Future PowerShell patches change the bundled JsonSchema.Net again] → Out
  of scope here. `oldest-pwsh` covers the minimum, and the main job covers
  the dev shell's current version.
