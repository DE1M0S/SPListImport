# Tasks

Prerequisites: `add-source-adapter-architecture` (neutral values) is
implemented. The field schema objects from `schema-discovery` are faked in
tests until that change is implemented.

## 1. Registry and contract

- [x] 1.1 Extend `src/Converters/ConverterRegistry.ps1` (the minimal registry from add-sharepoint-connection-and-schema-discovery: `Register-`/`Unregister-`/`Test-ImportValueConverter`) with converter lookup for the engine and the issue/result helpers (design D1). Verify with Pester tests: a registered type resolves, an unknown type is reported as unsupported, and a test-only converter registered at runtime is used without engine changes
- [x] 1.2 Implement the shared rules (null → omit without issue, single-value fields reject multi-item lists, one-item list → scalar, multi-value splitting with `multiValueDelimiter`, trimming, duplicate removal with a warning). Verify with Pester tests for each rule, including list vs. delimited string giving identical output

## 2. Text-like converters

- [x] 2.1 Implement the Text and Note converters (invariant rendering of decimals, booleans and dates; `text-line-break` for Text; HTML encoding for rich-text Note). Verify with Pester tests, including `a < b` and line breaks in rich text

## 3. Number converters

- [x] 3.1 Implement strict culture-aware number parsing (design D3: group check, culture separators, currency symbol for Currency, percent for ShowAsPercentage). Verify with Pester tests for `1.234,56` (de-DE), `1,5` (invariant → error), `1,2,3` (error), `12,50 €`, `45%`
- [x] 3.2 Implement the Number, Integer and Currency converters with 15-significant-digit rounding and its warning. Verify with Pester tests for `number-not-integer` and `number-precision-lost`

## 4. Boolean and date converters

- [x] 4.1 Implement the Boolean converter (fixed word list, D4). Verify with Pester tests for every accepted word in mixed case and for `maybe`
- [x] 4.2 Implement date parsing (D5: native, `dateFormats`, ISO 8601, culture fallback, numbers rejected). Verify with Pester tests for each step and for `45352` from a string
- [x] 4.3 Implement the time-zone policy (D6: site-local wall clock, offsets, invalid/ambiguous local times, date-only fields, range 1900-8900, Windows → IANA ID mapping). Verify with Pester tests for Berlin 09:00, 2024-03-31 02:30, 2024-10-27 02:30, a date-only `...T00:00:00Z` on a New York site, `date-has-time`, and 1899-12-31

## 5. Choice and URL converters

- [x] 5.1 Implement the Choice and MultiChoice converters (D7, fill-in rule). Verify with Pester tests for case canonicalization, fill-in warning, `choice-invalid` naming the unmatched item
- [x] 5.2 Implement the URL converter (D8). Verify with Pester tests for an address only, an address plus description, a description with a comma, a relative path, `ftp:`, and an address over 255 characters

## 6. Documentation

- [x] 6.1 Document the conversion rules per field type, the `culture`/`dateFormats`/`multiValueDelimiter` behavior and the issue codes in `docs/conversion.md`. Verify every documented issue code exists in the code and in a test

## 7. Integration check

- [x] 7.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
