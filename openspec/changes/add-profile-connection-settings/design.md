# Design

## Context

Profiles are validated in two layers (`src/Core/ImportProfile.ps1`): the
shipped JSON Schema (`schemas/import-profile.schema.json`) and a rule layer
for what the schema cannot say clearly (secret-like key names, `dryRun`,
supported versions, cultures). The rule layer rejects any key whose
normalized name matches `...|certificate`, which today also rejects a
thumbprint or certificate path.

The options object (`src/Core/Options.ps1`) already has a `connection.*`
section (`clientId`, `tenant`, `certificatePath`, `certificateThumbprint`,
`certificatePassword`, `deviceLogin`, `connection`), filled only from bound
parameters; `$script:ProfileSections` excludes it. `Save-ImportProfile`
writes `schemaVersion = $script:SupportedProfileSchemaVersion[-1]`.

Motivation: see proposal.md - Why. Requirements: the delta specs.

## Goals / Non-Goals

**Goals:**
- Version 2 profiles carry the non-secret sign-in settings.
- Version 1 profiles keep loading with identical results and errors
  (except the supported-versions text, which now names 1 and 2).
- The no-secrets rule keeps its strength: only two exact key paths are
  exempt.

**Non-Goals:**
- Any change to how sign-in works (`src/SharePoint/Connection.ps1` keeps
  its method selection), or which methods exist.
- Migrating version 1 files; there is no converter and none is needed.

## Decisions

### D1: Version-gated `connection` in one schema file

The schema accepts `schemaVersion` `enum [1, 2]` and declares `connection`
as a property; an `if {schemaVersion: const 1} then {not: {required:
[connection]}}` block rejects it in version 1. Editors therefore show the
same error as the tool. The rule layer adds the clearer message
"Connection settings need schemaVersion 2" at `/connection`, and suppresses
the raw schema message for the same pointer (the schema-message formatter
already merges messages per pointer).

Alternative: two schema files (`...v1.json`, `...v2.json`). Rejected: the
`$schema` reference in existing profiles would need to change, and the two
files would repeat everything.

### D2: Exempt exact paths, not key names

The secret-key check gets an allow list of JSON pointers:
`/connection/certificateThumbprint` and `/connection/certificatePath`.
The same key names anywhere else (for example `/options/certificatePath`)
still fail. `certificatePassword` inside `connection` fails like
everywhere else, because it is not on the list.

Alternative: drop `certificate` from the pattern. Rejected: it would let a
future `certificatePassword`-like key slip through at other levels.

### D3: Profile values merge into `connection.*` by path

`connection` joins `$script:ProfileSections`, but only the five profile
keys map; `connection.connection` and `connection.certificatePassword`
stay command-line only. After the normal path merge, a post-step applies
the method rule: if any of `-CertificateThumbprint`, `-CertificatePath`,
`-DeviceLogin` is bound, the three profile method values are cleared
before the bound ones are applied. If `-Connection` is bound, all profile
`connection.*` values are cleared (the existing parameter set already
forbids mixing `-Connection` with sign-in parameters).

The relative `certificatePath` is resolved against the profile directory
in the same place `source.path` is resolved today.

### D4: Save writes version 2 only when needed

`Get-ImportProfileDocument` writes `connection` with the effective
`clientId`, `tenant`, and the sign-in method (thumbprint, full certificate
path, or `deviceLogin: true`) when any of them is set and no connection
object was passed. `schemaVersion` is 2 if `connection` is written, else
1. The password is never read by the save code.

Alternative: always write the newest version. Rejected: a profile without
connection settings would become unreadable by older tool versions for no
gain.

### D5: Validation of values

`clientId`: GUID pattern. `tenant`: non-empty string (a tenant can be a
domain or a GUID; PnP validates it at sign-in). `certificateThumbprint`:
`^[0-9A-Fa-f]{40}$`. `deviceLogin`: boolean. "One sign-in method" is a
rule-layer check (clearer message than a schema `oneOf`).

## Risks / Trade-offs

- [A profile with a certificate path is copied to another machine] →
  the path resolves relative to the profile, and a missing file fails at
  sign-in with the existing message; documented in `docs/profiles.md`.
- [Users read "connection settings allowed" as "secrets allowed"] → the
  error for a password key names `-CertificatePassword` explicitly; docs
  show what may and may not go into `connection`.
- [Older tool versions see version 2] → they fail with "Unsupported
  schemaVersion. Supported versions: 1.", which is clear enough.

## Migration Plan

None required. Users opt in by changing `schemaVersion` to 2 and adding
`connection`. Rollback: remove `connection` and set version 1.
