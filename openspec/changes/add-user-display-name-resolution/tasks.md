# Tasks

## 1. Option

- [x] 1.1 Add `options.resolveUserDisplayNames` (boolean) to `schemas/import-profile.schema.json`, the option path `ResolveUserDisplayNames` and the default `false` in `src/Core/Options.ps1`, and the switch `-ResolveUserDisplayNames` with help to `src/SPListImport.psm1` (D1). Pass the option into the resolver settings.
- [x] 1.2 Unit tests: the profile sets it; `-ResolveUserDisplayNames:$false` overrides it; `"yes"` is rejected at `/options/resolveUserDisplayNames`. Add a valid profile fixture that uses the option.

## 2. Resolver

- [x] 2.1 Build the `SiteUsersByTitle` index in the `Get-PnPUser` pass, with person principals only (D3).
- [x] 2.2 Add exact display-name matching on the people picker's `DisplayText`, for the resolved entity and for `MultipleMatches`, with users only (D3).
- [x] 2.3 In `Resolve-ImportUserValue`, add display-name resolution after the group check when the option is on (D2). Take the union of both sources by account: 0 → `user-not-found`, more than 1 → `user-ambiguous`, 1 → site user ID or `PendingUser` with `user-will-be-added`. Then apply the selection-group check (D4).
- [x] 2.4 Add the `user-identifier-invalid` hint when the option is off (D6).
- [x] 2.5 Unit tests with PnP mocks for each scenario in the delta spec:
  - a site user;
  - a directory-only user;
  - a similar name only;
  - a group name that wins;
  - two site users with the same name;
  - a site user plus a different directory namesake;
  - a site user missing from the directory still resolves;
  - an identifier never uses display-name matching;
  - option off → `user-identifier-invalid`;
  - UserMulti with one ambiguous item;
  - one picker call per distinct name per run;
  - no message contains the name.

## 3. Report

- [x] 3.1 Mark display-name resolutions (`MatchedBy`), count marked items and distinct keys in the conversion stage (D5). Add `displayNameMatches` to the report model and the note to the notes builder. Unit tests: the note appears with correct counts, contains no name, and is absent when nothing matched by name.

## 4. Integration test and docs

- [ ] 4.1 Extend `tests/Integration/FieldResolvers.Tests.ps1`: resolve a test user by display name on the test list, and check the picker's `DisplayText` against the user's `Title` (design risks). Run against the test tenant before archiving.
- [x] 4.2 Update `docs/resolvers.md` (people table: display names with the option; how matching and ambiguity work; the delimiter warning), `docs/profiles.md` (option row), `docs/reports.md` (`displayNameMatches`, the note), and the README troubleshooting row for `user-identifier-invalid`.

## 5. Verification

- [x] 5.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md`: an archive item after `add-field-resolvers` and after task 4.1 has run, and a Done entry.
