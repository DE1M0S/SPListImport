# Proposal

## Why

Recurring imports (the same export into the same list every week) should
not need the mapping and options retyped (req-de.md §6, §8 Phase 3 "JSON
import profiles"). A profile format is a long-lived contract. Users keep
profiles for years, and a future C# implementation must read the same files
(§2.3, §10.8). So it needs a versioned, schema-defined format, and safety
rules that stop profiles from carrying secrets or switching off the dry run.

## What Changes

- **JSON import profile** with a required `schemaVersion` (1), validated
  against a JSON Schema shipped in the repo (`schemas/import-profile.schema.json`).
- **Content:** `siteUrl`, `listName`; a `source` object (`path`, `format`,
  `worksheet`, `headerRow`, `delimiter`, `encoding`, `recordPath`); an
  optional `mapping` (source field → target internal name, or `null` to
  ignore a field); an `options` object (`culture`, `multiValueDelimiter`,
  `dateFormats`, `batchSize`, `continueOnError`, `lookupKeyFields`).
- **Strict validation before anything else happens:** unknown keys are
  rejected, all errors are reported at once with a JSON pointer, and nothing
  connects to SharePoint while the profile is invalid.
- **No secrets and no authentication settings** in profiles. Keys that look
  like secrets get a dedicated error.
- **No `dryRun` key.** **Deliberate deviation from req-de.md §6**, whose
  example has `"options": {"dryRun": true}`. A profile must never be able to
  turn on a real import. Only the `-Execute` parameter of `Import-SPListData`
  can. A `dryRun` key gets an error that explains this.
- Relative `source.path` values are resolved against the profile file's
  directory.
- Documented defaults: `culture` = `invariant`, `multiValueDelimiter` = `;`,
  `batchSize` = 100, `continueOnError` = true.
- An example profile with fictional data in `profiles/`, and schema
  validation of `profiles/*.json` in `build/Invoke-Checks.ps1` (CONTRIBUTING
  checklist item 6).

Out of scope: writing or saving profiles from the tool (interactive mapping,
`mapping-assistance`), precedence of command-line parameters over profile
values (`import-command`), the meaning of each option (owned by the
consuming capabilities: source options → source adapters, `culture` /
`dateFormats` / `multiValueDelimiter` → `value-conversion`,
`lookupKeyFields` → `field-resolvers`, `batchSize` / `continueOnError` →
`import-execution`), YAML or PSD1 profiles, profile inheritance, and
environment-variable substitution.

## Capabilities

### New Capabilities

- `import-profiles`: the import-profile file format, its JSON Schema,
  loading, validation, path resolution and defaults, and the rules against
  secrets and dry-run overrides in profiles.

### Modified Capabilities

None.

## Impact

- Covers req-de.md **§6** fully (with the recorded `dryRun` deviation),
  **§8 Phase 3** "JSON import profiles", the profile parts of **§7** ("no
  passwords or tokens in profiles") and **§2.3 / §10.8** (an
  implementation-independent format).
- Code: `src/Core/ImportProfile.psm1`, `schemas/import-profile.schema.json`,
  `profiles/example.json`, `tests/Unit/Core/`. `build/Invoke-Checks.ps1`
  gains a profile-validation check.
- Other changes rely on the option names and defaults defined here.
  `import-command` maps parameters onto the same names.
- **Safety guarantees:** strengthens them. The dry-run default cannot be
  overridden by a profile, and secrets cannot be stored in profiles. No
  effect on insert-only or validation-first.
