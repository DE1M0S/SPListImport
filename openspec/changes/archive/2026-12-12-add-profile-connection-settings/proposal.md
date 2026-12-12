# Proposal

## Why

A recurring import repeats the same sign-in settings on every run: the
Entra ID client ID, the tenant, and for unattended runs the certificate.
None of these are secrets, but the import-profiles capability rejects every
authentication setting, so a scheduled job has to carry them in its command
line while everything else lives in the profile. This was deferred as "Later:
non-secret connection settings in a later profile `schemaVersion`" in
`TODO.md`.

## What Changes

- New profile format version: `schemaVersion` 2. Version 1 stays valid and
  unchanged.
- A version 2 profile MAY contain a `connection` object with the non-secret
  sign-in settings `clientId`, `tenant`, `certificateThumbprint`,
  `certificatePath` and `deviceLogin`. A version 1 profile with `connection`
  is rejected with a hint to use version 2.
- Secrets stay forbidden everywhere: a certificate password, client secret
  or token is still rejected in any profile version. The certificate
  password stays a run-time secure string (`-CertificatePassword`).
- A relative `connection.certificatePath` is resolved against the profile's
  directory, like `source.path`.
- Precedence: command-line values override profile values. The sign-in
  method (certificate thumbprint, certificate file, device login) counts as
  one setting: a method given on the command line replaces the profile's
  method entirely. A passed `-Connection` object ignores the profile's
  `connection` settings.
- `-SaveProfile` writes the non-secret connection settings of the run, and
  writes `schemaVersion` 2 only when it writes a `connection` object, so
  profiles without one stay readable by older versions of the tool.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `import-profiles`: version 2 format, the `connection` object, the secret
  rule renamed and narrowed to secrets, relative certificate paths, and the
  precedence of the sign-in method.
- `mapping-assistance`: "Save the confirmed mapping as a profile" also
  writes the non-secret connection settings.

The `sharepoint-connection` capability (still in the active change
`add-sharepoint-connection-and-schema-discovery`) is unchanged: its scenario
"Password in a profile" still holds, and the sign-in methods themselves do
not change. Historical source: req-de.md §6 (import profiles) and §9
(authentication), which kept authentication out of profiles; this change
deviates on purpose for non-secret settings only.

Out of scope: storing secrets in any form (including encrypted ones),
credential managers, national clouds, and a `connection` key for an existing
PnP connection object.

## Impact

- Safety guarantees: none affected. Insert-only, dry-run default and
  validation-first are unchanged; the no-secrets guarantee is kept and
  tested.
- Code: `src/Core/ImportProfile.ps1` (supported versions, rule layer),
  `src/Core/Options.ps1` (merging `connection.*` from the profile),
  `src/Core/MappingAssistance.ps1` (`Save-ImportProfile`),
  `schemas/import-profile.schema.json`.
- Docs: `docs/profiles.md`, `docs/sharepoint-connection.md`, README.
- Tests: profile fixtures (valid/invalid v2), option precedence, save.
- Compatibility: version 1 profiles behave exactly as before. Older tool
  versions reject a version 2 profile with "Unsupported schemaVersion".
