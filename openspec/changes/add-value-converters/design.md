# Design

## Context

Converters sit between mapping and validation. Their input is a neutral value
(`source-adapters`: null, string, decimal, bool, date-time, list), the target
field's schema (from `schema-discovery`), and the import settings
(`culture`, `dateFormats`, `multiValueDelimiter`; names owned by
`import-profiles`). The output feeds `record-validation` and, for valid
records, `import-execution` (`Add-PnPListItem -Values`). The motivation is in
proposal.md.

req-de.md §5 sketches a `switch ($Field.TypeAsString)` inside one
function. This design replaces that switch with a registry, as the same
section's "independently testable converters" and §10.7 require.

## Goals / Non-Goals

**Goals:**

- Converters are pure functions: no SharePoint calls, no global state, fully
  testable in Pester without mocks.
- Identical neutral input and settings always give identical output.
- No silent data change. Anything ambiguous is an error or a warning.

**Non-Goals:**

- Resolving users, lookups and terms (they need SharePoint reads, see
  `add-field-resolvers`). They do use the same registry.
- Field constraints (required, max length, min/max, uniqueness), covered by
  `record-validation`.

## Decisions

### D1: Converter contract and registry

```text
ConvertTo-<Type>FieldValue -Value <neutral> -Field <field schema> -Context <settings>
  -> @{ Value = <SharePoint-ready value or $null>; Issues = @(<issue>...) }
```

`src/Converters/ConverterRegistry.ps1` maps `TypeAsString` to a converter
function name. `Integer` reuses the Number converter with a whole-number
check, and `Note` reuses the Text converter with the rich-text and line-break
rules switched. Resolvers (`add-field-resolvers`) register in the same
registry with a flag that they need a SharePoint context. The engine treats
both the same way.

Issue shape (shared decision): `@{ Severity = 'Error'|'Warning'; Code =
'kebab-case'; Field = <internal name>; Message = <text>; Value = <source
value> }`. `Value` is kept separate from `Message`, so reporting can redact
it (req-de.md §7).

Rejected: the `switch` from req-de.md §5, because every new type would be an
engine edit. Also rejected: PowerShell classes per converter, because classes
in modules complicate reload in Pester, and plain functions are simpler to
port to C#.

### D2: Null means "omit"

The converter returns `Value = $null` with no issue, and `import-execution`
leaves the key out of the `-Values` hashtable. Sending an explicit empty value
would overwrite SharePoint defaults. Whether a missing value is allowed is
decided by `record-validation` (required fields).

### D3: Strict, culture-aware number parsing

The parse uses `NumberStyles.AllowLeadingWhite | AllowTrailingWhite |
AllowLeadingSign | AllowDecimalPoint | AllowThousands` with the
`culture`'s `NumberFormatInfo`, plus `AllowCurrencySymbol` for Currency.
`[decimal]::TryParse` accepts thousands separators anywhere (`1,2,3` → 123),
so a regex check on group positions runs first: the integer part must be
`\d{1,3}(<sep>\d{3})*` or contain no separator at all. Under the invariant
default, a German `1,5` therefore fails instead of becoming 15. Rejected:
auto-detecting the culture per value. `1,234` and `1.234` are valid in both
cultures, so guessing would silently produce values 1000 times off.

SharePoint stores numbers as double. The output is `[double]` after rounding
to 15 significant digits; the warning comes from comparing that with the
decimal input.

### D4: Boolean word list is fixed and culture-independent

`true/false, yes/no, 1/0, ja/nein`. A fixed list is predictable and small.
A culture-dependent list would make the same file behave differently per
profile, for little gain. `x`/empty checkbox conventions are rejected because
"empty" already means null (D2).

### D5: Date parsing order and no serial-number guessing

The order is: native `[datetime]` → each `dateFormats` pattern via
`ParseExact` (culture for month names) → ISO 8601 (`yyyy-MM-dd`,
`yyyy-MM-ddTHH:mm[:ss[.fff]][K]`) → only if `dateFormats` is empty, the
culture's `ShortDatePattern` and `ShortDatePattern + ShortTimePattern`.
Decimals are rejected. Excel serial dates are decoded by the XLSX adapter
(source knowledge); a number reaching this converter came from a text source
or a number-formatted cell, and treating it as a date would be a guess.

### D6: Wall-clock semantics in the site's time zone

Users type and read times as SharePoint displays them, which is the site's
regional time zone. Excel and CSV values carry no offset. Interpreting them as
site-local keeps "09:00 in Excel" at "09:00 in SharePoint". Rejected: UTC,
which would shift every Excel time by the site offset. Also rejected: the time
zone of the machine running the import, which would make results depend on
where the script runs.

The converter receives the site's `TimeZoneInfo` (from `schema-discovery`
via the context), converts with `TimeZoneInfo.ConvertTimeToUtc`, and writes
UTC ISO 8601. For invalid and ambiguous local times it checks
`IsInvalidTime`/`IsAmbiguousTime` before converting. (Updated 2026-12-09:
schema discovery already supplies the resolved `TimeZoneInfo` in
`$Context.Schema.TimeZone.TimeZoneInfo`. SharePoint gives no Windows ID, so
schema discovery maps its time zone number through a table and checks the
offset. No Windows-to-IANA step is needed here.)

Date-only fields: the calendar date components as written (offset ignored,
time must be 00:00 in the value's own notation) are written as midnight
site-local. This matches what SharePoint does when a user picks a date.

### D7: Choice canonicalization

Comparison uses `OrdinalIgnoreCase` after trimming, and the output is the
field's own choice string. Two choices that differ only by case cannot exist
in SharePoint, so a match is never ambiguous.

### D8: URL value format

`address, description` is the format SharePoint itself uses for URL fields in
exports and in the classic UI, and PnP's `-Values` accepts it. Splitting at
the first `", "` allows commas in the description. Only `http`, `https` and
`mailto` are accepted; `file:` and relative paths are rejected, because they
fail or behave inconsistently in SharePoint Online.

## Risks / Trade-offs

- [SharePoint's site time zone list uses Windows IDs, which may not map on
  every platform] → if the mapping fails, the import stops before conversion
  with a clear message. Covered by a test with a Windows ID on Linux.
- [Items that contain the `multiValueDelimiter` cannot be expressed in a
  delimited string] → use a different delimiter, or a source with native lists
  (XML/JSON).
- [The fixed boolean list may miss local words (`oui`, `si`)] → adding words
  later is backward compatible, because they are errors today.
- [Number shown as percentage depends on the field's `ShowAsPercentage`
  schema property] → `schema-discovery` must expose it. If it is missing, `%`
  is an error, never silently ignored.

## Migration Plan

None. This is greenfield code.

### Implementation notes (2026-12-10)

- **Files:** `src/Converters/ConverterRegistry.ps1` (registry, built-in
  registrations by command name), `ValueConversion.ps1` (contract helpers,
  settings, shared rules, the dispatcher `ConvertTo-ImportFieldValue`), one
  `<Type>Converter.ps1` per converter, and `ConversionStage.ps1`. Registering
  by name lets the registry register the built-ins regardless of file load
  order, so schema discovery already sees them as supported.
- **Contract parameter:** converters take `-Settings` (culture, date formats,
  delimiter, site `TimeZoneInfo`, connection for resolvers), not `-Context`,
  to keep it apart from the engine's context hashtable. Registry entries
  carry `RequiresConnection` for resolvers.
- **Shared rules live in the dispatcher.** Converters receive a non-null
  scalar, or for multi-value fields (`MultiChoice`, types ending in `Multi`,
  or `AllowMultipleValues`) an array of trimmed, de-duplicated items.
  Duplicates compare case-insensitively on the invariant text; MultiChoice
  also removes items that become equal after canonicalization.
- **Outputs:** Number and Currency `[double]`; Integer `[int]` (a value
  outside the 32-bit range is `number-invalid`); Boolean `[bool]`; DateTime a
  UTC ISO 8601 string (`yyyy-MM-ddTHH:mm:ssZ`; date-only fields write
  midnight site-local); MultiChoice `[string[]]`; URL `"address,
  description"`. Text renders decimals without trailing zeros
  (`1234.50` → `1234.5`).
- **Dates:** a pattern with an offset specifier (`z`, `K`) is used only when
  the text ends with an offset, because .NET otherwise silently assumes the
  machine's offset. A native `[datetime]` with `Kind` Utc is an instant.
- **Record model:** the stage stores the converted values in `Record.Values`
  (ordered, internal name → value, nulls left out). Record issues gained an
  optional `Value` (the offending value, never in `Message`); conversion
  issues name the target internal name in `Field`.
- **`unsupported-field-type` and column-mapping:** column-mapping already
  keeps unsupported fields out of automatic matching and stops the run on a
  manual mapping to one (`mapping-target-unsupported`). Through the pipeline,
  the conversion error is therefore a safety net (for example a converter
  removed at runtime). The dry-run listing of unsupported fields is the field
  overview of schema discovery.
- **No Windows → IANA step** here (see D6 update); schema discovery delivers
  the resolved `TimeZoneInfo`.
- **Test pitfall:** a PowerShell `[decimal]'…'` cast goes through `double`,
  so tests for precision use `[decimal]::Parse`.
