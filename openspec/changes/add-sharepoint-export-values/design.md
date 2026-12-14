# Design

## Context

Conversion runs in two places that must read a value the same way:

- `ConvertTo-ImportFieldValue` (`src/Converters/ValueConversion.ps1`) applies
  the shared rules for each record and field. For a multi-value field it
  splits strings with `Get-ImportValueItem`, at `Settings.MultiValueDelimiter`.
  For a single-value field it rejects a list of several items
  (`multiple-values-not-allowed`). Then it calls the converter of the field
  type.
- `Initialize-ImportResolution` (`src/Converters/ResolverCache.ps1`) collects
  the distinct items of every resolver field over all records before any
  record is converted, with the same `Get-ImportValueItem` call. The
  per-record conversion then only reads the cache.

`ConvertTo-TextFieldValue` (`src/Converters/TextConverter.ps1`) rejects any
line break in a Text value. The option itself works like
`resolveUserDisplayNames`: profile `options`, a switch, and a field of the
conversion settings (`New-ImportConversionSetting`).

## Goals / Non-Goals

**Goals:**

- Read the three notations of a SharePoint list export when the user asks for
  it, in both conversion paths alike.
- Leave every value that is not in export notation as it is today.

**Non-Goals:**

- Using the source IDs of lookups for anything.
- Other notations (see proposal, out of scope).

## Decisions

### D1: Option in `options`, switch on the command line

`options.sharePointExportValues` (boolean, default `false`) goes into the
profile schema, `$script:OptionPaths` (`SharePointExportValues`) and the
defaults. `-SharePointExportValues` is a `[switch]` on `Import-SPListData`.
`New-ImportConversionSetting` gets `SharePointExportValues`, set by the
conversion stage. The report's option list includes it.

### D2: One preprocessing function for both paths

A new function, `ConvertFrom-ImportExportNotation -Value -Field -Settings`,
returns the value as the export means it. It is called at the start of
`ConvertTo-ImportFieldValue` (after the PSObject unwrap) and in
`Initialize-ImportResolution` (before the item collection). Without the
option, or for a value that is not a string, it returns the value unchanged.

For Lookup and LookupMulti fields, it splits the string at `;#`, trims the
parts and drops empty parts (an export may start or end with `;#`). If there
are at least two parts, an even number, and every second part is a whole
number (`^\d+$`), the result is the **list** of the other parts, the labels.
Otherwise the value is returned unchanged.

Because the result is a list, the existing shared rules do the rest:

- a Lookup field with one pair gets a one-item list;
- a Lookup field with several pairs gets `multiple-values-not-allowed`;
- a LookupMulti field gets its items.

Alternative considered: parsing in `Resolve-ImportLookupValue`. Rejected,
because the resolver receives items after the split at `;`, and by then
`Alpha;#17` has become `Alpha` and `#17`. The cache key would also differ
between the two paths.

### D3: `;#` as the delimiter

In `Get-ImportValueItem`, when `Settings.SharePointExportValues` is on and a
string contains `;#`, the delimiter is `;#`. Otherwise it is
`MultiValueDelimiter`, as today. This covers MultiChoice, UserMulti,
TaxonomyFieldTypeMulti, and a LookupMulti value without IDs
(`Alpha;#Beta`). One string never mixes both delimiters in an export, so no
second split is needed.

### D4: Trimming in the Text converter

`ConvertTo-TextFieldValue`, for a Text field with the option on and a string
value, removes white space from both ends (`String.Trim()`, which covers
line breaks, tabs, spaces and non-breaking spaces). If the text changed, the
result carries the warning `text-trimmed` ("Line breaks or spaces at the
start or end of the value for the field '…' were removed."), and the line
break check runs on the trimmed text. The message contains no value.

Note fields keep their line breaks, and other types do not change. Text
values from typed cells (numbers, dates) are not strings, so they are not
affected.

## Risks / Trade-offs

- [A real lookup label of the form `X;#12`] → With the option on, it would be
  read as the label `X`. That is accepted: the option is opt-in and meant for
  SharePoint exports, which write that notation. The label must still match
  exactly one item of the target list.
- [Lookup labels that differ between source and target list] → They give
  `lookup-not-found`, as for any other value. The dry run shows them.
- [`;#` inside a value of a plain multi-value field] → It is split there.
  SharePoint does not allow `;#` in choice or term labels, so this does not
  happen with an export.
