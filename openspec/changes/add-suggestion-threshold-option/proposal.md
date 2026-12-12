# Proposal

## Why

Mapping suggestions use a fixed similarity threshold of 75 %. With very
short or very similar field names (for example `Kst1`, `Kst2`) that is too
lax and produces noise; with heavily abbreviated export headers it is too
strict and suggests nothing. Users cannot tune it today. Deferred as
"Later: a user-configurable fuzzy-similarity threshold" in `TODO.md`.

## What Changes

- New parameter `-SuggestionThreshold` on `Import-SPListData`: the minimum
  similarity in percent (integer 50-100) for a target to be suggested.
  Default 75, which is the current behavior.
- New profile option `options.suggestionThreshold` with the same range,
  in every profile version. Command line overrides the profile.
- The effective threshold appears with the other effective options in the
  report.
- Suggestions stay suggestions: nothing about confirmation, the
  interactive dialog or non-interactive warnings changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `mapping-assistance`: adds "Configurable similarity threshold"; the
  existing "Similarity suggestions" requirement already speaks of "the
  similarity threshold" and is unchanged.
- `import-profiles`: adds the option `options.suggestionThreshold`.

Historical source: req-de.md §5.3 (fuzzy matching with confirmation,
FR-05). Out of scope: changing the similarity algorithm, the number of
suggestions (three), the short-name rule, and any automatic application of
suggestions.

## Impact

- Safety guarantees: none. Suggestions are never applied without
  confirmation, whatever the threshold.
- Code: `src/Core/MappingAssistance.ps1` (threshold from the options instead
  of `$script:MappingSuggestionThreshold`), `src/Core/Options.ps1`,
  `src/SPListImport.psm1` (parameter and help),
  `schemas/import-profile.schema.json`, `src/Core/ImportProfile.ps1` only if
  the schema cannot express the range (it can).
- Docs: `docs/mapping.md` § Suggestions, `docs/profiles.md`.
- Compatibility: additive; without the option nothing changes. An older
  tool version rejects a profile that uses the new key as an unknown key.
- Independent of the other proposed changes: it only adds requirements, so
  it can be archived in any order.
