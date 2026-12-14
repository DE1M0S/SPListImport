# Proposal

## Why

The tenant dry run on 2026-12-14 used a SharePoint list exported to Excel as
its source. After the person fields, most of the remaining invalid values
came from the notation of that export, not from bad data:

- **Lookup values** are written as `Label;#ID`, and several as
  `Label;#ID;#Label;#ID`. The ID belongs to the **source** list, so it means
  nothing in the target. About 430 values of one lookup field failed with
  `lookup-not-found`.
- **Multi-value fields** (managed metadata, choices, people) join their items
  with `;#`, for example `EVZ;#STV`. Split at the default delimiter `;`,
  that gives the items `EVZ` and `#STV`, and the second one never matches.
- **Single-line text** values carry line breaks at the start or end (cell
  wrapping in the export). About 250 values failed with `text-line-break`,
  although the text itself is one line.

A SharePoint-to-SharePoint migration is the main use case of the tool. Without
this change, the user has to rewrite the exported file by hand before every
run.

## What Changes

- New option `sharePointExportValues` (profile `options`, boolean, default
  `false`) and switch `-SharePointExportValues`. The user chose its own change
  with its own option on 2026-12-14. Without it, nothing changes.
- With the option:
  - **Lookup and LookupMulti:** a value in the export notation
    `Label;#ID[;#Label;#ID…]` is read as its labels. The IDs are ignored. The
    labels are then resolved against the target's lookup list as usual
    (key field, `lookup-not-found`, `lookup-ambiguous`).
  - **Other multi-value fields:** a string that contains `;#` is split at `;#`
    instead of the `multiValueDelimiter`.
  - **Single-line text (Text):** line breaks and spaces at the start and end
    are removed, with the warning `text-trimmed`. A line break inside the
    text stays the error `text-line-break`.
- Docs: `docs/conversion.md`, `docs/resolvers.md` (lookups),
  `docs/profiles.md` (option), README (a section on importing a SharePoint
  export, and troubleshooting rows).

Out of scope:

- Mapping the source list's lookup IDs to target IDs. The IDs are dropped;
  only the label is used.
- Other export notations: managed metadata `Label|GUID`, the people notation
  `ID;#Name`, and the old notation with leading and trailing `;#` beyond
  dropping empty items.
- Trimming Note (multi-line) fields or other field types.
- Data questions from the same dry run (an unknown term, choices that do not
  exist). Those are content fixes for the user, not notation.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `value-conversion`: "Text and Note values" (the error now applies to a line
  break inside the text when the option is on), "Multi-value input" (the
  `;#` delimiter). New requirements "SharePoint export lookup notation" and
  "Edge whitespace in single-line text".
- `import-profiles`: new requirement "SharePoint export values option".

## Impact

- Code: `src/Converters/ValueConversion.ps1` (option in the conversion
  settings, `;#` splitting, the lookup notation before resolution),
  `src/Converters/TextConverter.ps1` (trimming), `src/Core/Options.ps1`,
  `src/Converters/ConversionStage.ps1`, `src/SPListImport.psm1` (switch,
  help), `schemas/import-profile.schema.json`, the report's option list, and
  unit tests. No new SharePoint calls, so no integration test is needed.
- Safety guarantees: writes limited to the write mode, the dry-run default
  and validation-first are unchanged. The option changes only how source text
  is read. A lookup label still has to match exactly one item of the target
  list, so a dropped ID cannot select a wrong item silently.
- Historical requirements: extends req-de.md FR-05 (data type detection and
  conversion).
