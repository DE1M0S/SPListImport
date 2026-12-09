# Design

## Context

There is no code yet. req-de.md §6 shows a flat example (`siteUrl`,
`listName`, `worksheet`, `mapping`, `options.{dryRun,batchSize,continueOnError}`).
Since then, the source abstraction (`source-adapters`) has added more
source options, and the shared decision is that only `-Execute` starts a
real import. The runtime is pwsh ≥ 7.4, and the dev shell has pwsh 7.6.9.

Probe on 2026-12-09 with pwsh 7.6.9 (scratch script, not committed):

- `Test-Json -SchemaFile` reports only the **first** error, as a single
  message (`… at '/x'`).
- PowerShell bundles **JsonSchema.Net 7.0.0** (loaded by `Test-Json`).
  `[Json.Schema.JsonSchema]::FromFile(...).Evaluate(node, options)` with
  `OutputFormat = List` returns **all** errors, each with its instance
  location as a JSON pointer (`/options/batchSize :: 0 should be at least 1`).

## Goals / Non-Goals

**Goals:**

- One schema file that is the single source of truth for the structure,
  shared by the tool, editors, CI and a future C# port.
- Error messages a non-developer can act on: every problem at once, with a
  location.

**Non-Goals:**

- Semantic validation against SharePoint (does the list exist, does the
  mapped field exist). That happens later, in `schema-discovery` and
  `column-mapping`.
- Saving profiles (`mapping-assistance`).

## Decisions

### D1: Structure: `source` and `options` objects instead of the flat §6 layout

```json
{
  "$schema": "../schemas/import-profile.schema.json",
  "schemaVersion": 1,
  "siteUrl": "https://contoso.sharepoint.com/sites/pmo",
  "listName": "Projects",
  "source": { "path": "projects.xlsx", "worksheet": "Import", "headerRow": 1 },
  "mapping": { "Project Name": "Title", "Due Date": "DueDate", "Internal notes": null },
  "options": { "culture": "de-DE", "multiValueDelimiter": ";", "dateFormats": ["dd.MM.yyyy"],
               "batchSize": 100, "continueOnError": true,
               "lookupKeyFields": { "Customer": "CustomerNumber" },
               "duplicateCheckFields": [ "Title", "DueDate" ] }
}
```

Grouping source options keeps them apart from target options as formats grow
(`recordPath` for JSON in V2 and XML in V3). `siteUrl`, `listName`, `mapping` and
`options.batchSize` / `options.continueOnError` keep their §6 names, so a §6
profile needs only three edits: add `schemaVersion`, move `worksheet` into
`source`, and remove `dryRun`. Rejected: a fully flat layout (name clashes
such as a future source `encoding` vs. report encoding).

### D2: Two validation layers, one error list

1. **Schema layer:** JsonSchema.Net (bundled with pwsh) evaluates the
   profile against `schemas/import-profile.schema.json` with list output.
   This covers types, ranges, `additionalProperties: false`, the `https`
   pattern and `schemaVersion: const 1`.
2. **Rule layer** (PowerShell, `src/Core/ImportProfile.ps1`): the rules JSON Schema
   cannot express clearly. These are secret-like key names (with a dedicated
   message), `dryRun` (with a dedicated message), culture names
   (`[cultureinfo]::GetCultureInfo` lookup), and the `dateFormats` sanity
   check.

The errors of both layers are merged, deduplicated by pointer, and reported
together. A `dryRun` or `clientSecret` key fails both layers, and the rule
layer's message wins, because it explains *why*. Rejected: `Test-Json`
(first error only, no pointer list). A custom PowerShell-only validator was
also rejected, because it would duplicate the schema and drift from it, and
editors and C# could not use it.

### D3: Secret detection by key-name substrings, outside user-data objects

The keys of `mapping` and `options.lookupKeyFields` are source or SharePoint
field names (user data), so they are excluded. A column named `Token` is
legitimate. Everywhere else, unknown keys are rejected anyway. The dedicated
check exists so that the message says "secrets do not belong here" instead
of "unknown key", and so that the value is never echoed. Profile error
messages never contain values (the same rule as `import-reporting` D5).

### D4: No authentication settings at all, not even non-secret ones

Client ID, tenant and certificate thumbprint are not secrets, but they are
tenant-specific credentials metadata, and the authentication flow belongs to
`sharepoint-connection`. V1 keeps profiles portable between users and
tenants by leaving connection details on the command line or in an existing
PnP connection. This can be relaxed later by a new `schemaVersion` if
unattended runs need it (see Open Questions).

### D5: `schemaVersion` as an integer `const`

Any structural change bumps it. The loader keeps a list of supported versions
and can migrate older versions in memory later. Rejected: semver strings,
which are overkill for a file format.

### D6: Path resolution relative to the profile file

The profile and its data usually travel together (shared folder, scheduled
task). Resolving relative to the current directory would break as soon as
the task runs from another working directory. Absolute paths are used as
given.

### D7: Check in `build/Invoke-Checks.ps1`

A new check validates `profiles/*.json` (and `tests/Fixtures/profiles/valid/*.json`)
with the same two-layer validator, and expects every file in
`tests/Fixtures/profiles/invalid/` to fail. It is skipped only when there is
no profile file, following the "never skip a validator whose input changed"
rule.

### Implementation notes (2026-12-09)

- The code is in `src/Core/ImportProfile.ps1`, a file dot-sourced into the
  module like every other stage file (module skeleton D1), not a separate
  `.psm1`.
- JsonSchema.Net is loaded with `Add-Type` from `$PSHOME`, and the schema is
  built with `JsonSchema.FromText`. `FromFile` registers the schema URI
  globally, so a second module import in the same session would collide.
- The library's raw messages contain values (`0 should be at least 1`).
  Messages are therefore built from the failing keyword and the schema node
  (`Must be at least 1.`), which keeps D3's no-values rule. A missing
  required key is reported at its own pointer (`/schemaVersion`).
- `anyOf` is avoided in the schema. List output reports the errors of
  failing `anyOf` branches even when the whole profile is valid. The mapping
  value uses `"type": ["string", "null"]` instead.
- ICU accepts names such as `de_DE`, so `culture` also has a schema pattern.
  The rule layer then looks the name up with `predefinedOnly`.
- Two additions within the spec:
  - Secret-like key names are matched after removing non-alphanumerics, so
    `client_secret` and `Api-Key` match too.
  - A top-level `worksheet` (the req-de.md §6 layout) gets a hint to use
    `source.worksheet`.
- The file is read as strict UTF-8 (BOM allowed). Invalid bytes are a
  profile error, not silently replaced characters.

## Risks / Trade-offs

- [JsonSchema.Net is an internal PowerShell dependency, and its version
  differs between pwsh releases (7.0.0 in pwsh 7.6.9). pwsh 7.4 bundles an
  older major version, whose API may differ] → wrap the call in one function
  with contract tests. CI runs on the flake's pwsh. If 7.4 support breaks,
  either raise the minimum to the tested version or add a fallback to
  `Test-Json` (first error only).
- [Substring matching (`certificate`) could reject a legitimate future key]
  → keys are defined by us, so avoid such names in the schema. The rule only
  affects non-user-data keys.
- [Users with §6-style profiles (with `dryRun`)] → the dedicated error message
  explains the change. There are no existing users yet.

## Migration Plan

None. This is the first profile format (`schemaVersion` 1).

## Open Questions

- Should a later `schemaVersion` allow non-secret connection settings
  (client ID, tenant, certificate thumbprint) for unattended runs? This is
  deferred to `sharepoint-connection` usage experience. It does not affect
  V1 specs, which reject them.
