# Tasks

## 1. Option

- [x] 1.1 Add `-SuggestionThreshold` (`[ValidateRange(50, 100)]`, help text) to `Import-SPListData`, the option path `options.suggestionThreshold` with default 75 in `src/Core/Options.ps1`, and the key in `schemas/import-profile.schema.json`; add a valid fixture with the key and an invalid one with 101, and verify the profile and option-precedence tests pass

## 2. Suggestions

- [x] 2.1 Use the effective threshold in `Get-ImportMappingSuggestion` with the rounded comparison (D1); Pester tests cover default 75 (76 % suggested), 90 (76 % not suggested), 60 (65 % suggested), and a score shown as 75 % suggested at threshold 75
- [x] 2.2 Update `docs/mapping.md` § Suggestions and `docs/profiles.md` with the option and its range, and verify the documented example matches a test

## 3. Wrap-up

- [x] 3.1 README "Changed" note; run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass; update `TODO.md` (remove the "Later" item, add a Done entry)

## Workflow follow-up

- Archive after the user merges the implementation PR (no tenant needed).
