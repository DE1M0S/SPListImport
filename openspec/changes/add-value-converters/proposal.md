# Proposal

## Why

SPListImport is schema-driven: the target field's type decides how a source
value is written (req-de.md §1, FR-05). Neutral source values (`source-adapters`)
still have to become values SharePoint accepts, and that has to work for
every source format, German and English number and date notations, and field
types that need no SharePoint lookup. Without a defined converter layer,
type logic would leak into the engine. req-de.md §5 warns against exactly that.

## What Changes

- A **converter registry** keyed by SharePoint `TypeAsString`. The engine
  asks the registry for a converter, so a new field type is one new converter
  plus one registry entry and the engine does not change (req-de.md §5, §10.7).
- **Unsupported field types** (no registered converter) are reported. A
  non-null value for such a field makes the record invalid, and the value is
  never written.
- Converters for **Text, Note, Number, Integer, Currency, Boolean, DateTime,
  Choice, MultiChoice, URL** (the FR-05 rows that need no SharePoint lookup).
  User, Lookup and Taxonomy are covered by `add-field-resolvers`.
- **Common rules:** null stays null and is left out of the write; native typed
  values are accepted as they are; strings are parsed using the profile options
  `culture` and `dateFormats`; multi-value fields accept lists or
  `multiValueDelimiter`-separated strings; a single-value field rejects more
  than one value.
- **Strict number parsing:** a thousands separator is accepted only in
  valid groups of three, so `1,5` can never silently become 15.
- **Date-time policy:** values without an offset are wall-clock times in the
  site's regional time zone. Date-only fields take the calendar date as
  written in the source.
- **Choice matching** is case-insensitive and writes the canonical choice
  text. Fill-in values are allowed only where the field allows fill-in.
- Data problems become issues with severity, a stable code, the field name and
  a message. Converters never throw for bad data.

Out of scope: User/UserMulti, Lookup/LookupMulti, Taxonomy (`add-field-resolvers`);
required-field, length, range and uniqueness checks (`add-record-validation`);
Geolocation, Location, Thumbnail, Image (modern), Calculated and other field
types (reported as unsupported); writing values (`import-execution`); rich-text
formatting beyond encoding plain text safely.

## Capabilities

### New Capabilities

- `value-conversion`: turns neutral source values into SharePoint-ready values
  for non-lookup field types. It covers the converter registry, unsupported
  types, the null rule, culture-aware number, boolean and date parsing,
  time-zone policy, choice matching, multi-value handling and URL values.

### Modified Capabilities

None.

## Impact

- Implements req-de.md FR-05 (rows Text, Note, Number, Currency, Boolean,
  DateTime, Choice, MultiChoice, URL; "unknown or unsupported field types are
  recognized and reported"), §5 (converter architecture), §9 (German and English
  number formats, different date formats, empty cells, invalid choice values),
  and §10 principles 1, 2 and 7.
- Code: `src/Converters/` (registry plus one module per type),
  `tests/Unit/Converters/`. No SharePoint access. The site time zone arrives
  as an input (from `schema-discovery`).
- Depends on: `add-source-adapter-architecture` (neutral values);
  `schema-discovery` delivering, for each field, `TypeAsString`, `Choices`,
  `FillInChoice`, `DisplayFormat`/date-only flag, `RichText`, and for the
  site, its regional time zone.
- Downstream: `record-validation` collects converter issues; `import-execution`
  writes converter output and must leave null values out of the payload.
- **Safety guarantees: none weakened.** Converters are pure functions without
  side effects. Never writing unsupported or unconvertible values strengthens
  validation-first.
