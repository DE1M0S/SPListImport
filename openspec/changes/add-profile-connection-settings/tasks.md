# Tasks

## 1. Profile format version 2

- [x] 1.1 Extend `schemas/import-profile.schema.json`: `schemaVersion` 1 or 2, the `connection` object (D1, D5) with version gating; update the `unsupported-version` fixture to version 3 and verify `build/Test-ImportProfiles.ps1` passes
- [x] 1.2 Rule layer in `src/Core/ImportProfile.ps1`: supported versions 1 and 2, the "need schemaVersion 2" message at `/connection`, the exact-path exemptions (D2) and the one-sign-in-method rule; add valid fixtures (`connection-app-only.json`, `connection-device.json`) and invalid fixtures (connection in v1, certificate password in `connection`, two methods, bad client ID, `options.certificatePath`) and verify the profile tests pass
- [x] 1.3 Document version 2 and `connection` in `docs/profiles.md` (what may go in, what never does) and verify the examples load with `Test-ImportProfiles`

## 2. Options and sign-in

- [x] 2.1 Merge profile `connection.*` into the options (D3): per-key `clientId`/`tenant`, method replacement, `-Connection` ignores profile settings, relative `certificatePath` against the profile directory; Pester tests with mocked `Connect-PnPOnline` show the profile's thumbprint used, replaced by `-DeviceLogin`, and ignored with `-Connection`
- [x] 2.2 Update `docs/sharepoint-connection.md` (sign-in settings from a profile, precedence) and verify the precedence table matches the tests

## 3. Save profile

- [x] 3.1 `Save-ImportProfile` writes `connection` and version 2 only when connection settings are set (D4), never the password; tests show version 2 with client ID, tenant and full certificate path, version 1 with a passed connection object, and no password text in the file
- [x] 3.2 Update the `-SaveProfile` section in `docs/mapping.md` and verify it matches the tests

## 4. Wrap-up

- [x] 4.1 README "Changed" note; run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass; update `TODO.md` (remove the "Later" item, add a Done entry)

## Workflow follow-up

- Archive after the user merges the implementation PR (no tenant needed:
  sign-in is mocked in unit tests).
