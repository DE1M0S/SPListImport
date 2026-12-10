# Tasks

Prerequisites: `add-value-converters` (registry, multi-value rules, issue
shape) is implemented. `sharepoint-connection` and `schema-discovery` field
data are mocked in unit tests until they exist.

## 1. Cache and two-phase resolution

- [x] 1.1 Implement `ResolverCache` and the distinct-value collection plus result mapping back to records (design D1). Verify with Pester tests that 500 records with one distinct value cause exactly one mocked SharePoint call, and that misses are cached too

## 2. User resolver

- [x] 2.1 Implement identifier validation (e-mail, UPN, claims login; display names rejected). Verify with Pester tests for each form and for `Adele Vance`
- [x] 2.2 Implement site-user lookup and the people-picker fallback (D2) with `Get-PnPUser` and `Invoke-PnPSPRestMethod` mocked. Verify with Pester tests: site user found, directory-only user gives `user-will-be-added`, no match gives `user-not-found`, several matches give `user-ambiguous`, and the message contains no identifier
- [x] 2.3 Implement groups for people-and-groups fields and the selection-group check (mock `Get-PnPGroupMember`). Verify with Pester tests for an allowed group, a group in a people-only field, and a user outside the selection group
- [x] 2.4 Implement the execute-time user ensure (mock `New-PnPUser`). Verify with Pester tests that it runs once per distinct user and only with `-Execute`, and never in a dry run
- [ ] 2.5 Add an integration test in `tests/Integration/` that resolves one existing and one unknown test user on the test site. Verify it passes against the test site (opt-in run)

## 3. Lookup resolver

- [x] 3.1 Implement key-field selection (`lookupKeyFields`, default display field, allowed field types, an error before validation for an unsupported key field). Verify with Pester tests
- [x] 3.2 Implement prefetch for small lookup lists and CAML `<In>` batches for large ones (D3), with `Get-PnPListItem` mocked. Verify with Pester tests for text (case-insensitive), numeric and ID keys, `lookup-not-found`, `lookup-ambiguous` with a count, and the non-indexed key warning
- [ ] 3.3 Add an integration test resolving a value in a test lookup list. Verify it passes (opt-in run)

## 4. Taxonomy resolver

- [x] 4.1 Implement the term-set load, anchor filtering and the label/path/GUID index (D4), with PnP taxonomy cmdlets mocked. Verify with Pester tests for the default label, a synonym label, a path, a GUID, and a term outside the anchor
- [x] 4.2 Implement the ambiguity, deprecated and not-available rules. Verify with Pester tests for the two `Berlin` terms (with and without a path), `term-deprecated`, `term-not-available`, and that no term is created in an open term set
- [ ] 4.3 Add an integration test resolving a term in a test term set. Verify it passes (opt-in run)

## 5. Multi-value and registration

- [x] 5.1 Register all six field types in the converter registry and wire multi-value handling (per-item issues, single-value fields reject several items). Verify with Pester tests for UserMulti with one unknown address and for LookupMulti/TaxonomyFieldTypeMulti

## 6. Documentation

- [x] 6.1 Document the accepted value forms, `lookupKeyFields`, the user-ensure exception and the known limitations (nested groups, large lookup lists) in `docs/resolvers.md`. Verify the examples match the tests

## 7. Integration check

- [x] 7.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
