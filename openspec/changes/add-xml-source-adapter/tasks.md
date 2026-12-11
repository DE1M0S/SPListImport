# Tasks

Prerequisites: `add-source-adapter-architecture` and
`add-json-source-adapter` are archived (shared nested-content policy and list
handling in converters). Re-check this task list against
the then-current specs before starting (it was written in 2026-12, before V1
was implemented).

## 1. Secure reader

- [x] 1.1 Add XML fixtures under `tests/Fixtures/xml/` (flat export, wrapper with record path, attributes, repeated elements, nested owner, `xsi:nil`, namespaces, malformed, DTD/XXE, billion-laughs). Verify each fixture is well-formed or malformed as intended
- [x] 1.2 Implement the `XmlReader` setup (design D1) and verify with Pester tests that the DTD/XXE and entity-expansion fixtures fail with the "DTD not supported" message and that no external file access happens

## 2. Record selection and fields

- [x] 2.1 Implement default record selection and the record-path option (D5). Verify with Pester tests for the default, a matching path and a non-matching path
- [x] 2.2 Implement field derivation (text-only children, `@` attributes, `xsi:nil`, empty → null, repeated → list, local names; D3/D4). Verify with Pester tests for each fixture case
- [x] 2.3 Implement `Get-XmlSourceInfo` (field union in order of first occurrence, nested-content warnings with counts; D2). Verify with Pester tests on the optional-element and nested-owner fixtures
- [x] 2.4 Implement locators (record index, start-tag line). Verify with a Pester test for record 5 on line 88

## 3. Registration and documentation

- [x] 3.1 Register `.xml` in the source registry. Verify with a Pester test
- [x] 3.2 Add an end-to-end dry-run test that sends an XML fixture with list values through mapping and conversion into a mocked MultiChoice field. Verify it produces the same converted value as the equivalent CSV `"Red;Blue"` and JSON `["Red","Blue"]` records (source-independent conversion)
- [x] 3.3 Document the XML options and the flat-field policy in `docs/sources/xml.md`. Verify the examples match the fixtures

## 4. Integration check

- [x] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
