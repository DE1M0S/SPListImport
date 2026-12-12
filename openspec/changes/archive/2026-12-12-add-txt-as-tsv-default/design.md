# Design

## Context

`src/Sources/SourceRegistry.ps1` registers `tsv` with the extensions
`.tsv` and `.tab`; format selection compares the lower-cased extension.
`src/Sources/CsvSource.ps1` reads CSV and TSV with one parser; TSV uses the
tab unless `-Delimiter` is set. Encoding: byte-order mark (so UTF-16
"Unicode Text" works), else strict UTF-8.

## Goals / Non-Goals

**Goals:**
- `.txt` works without options for tab-delimited exports.
- A comma- or semicolon-delimited `.txt` fails loudly instead of being
  read as one wide column.

**Non-Goals:**
- Guessing the delimiter of `.txt` files (switching to CSV on its own).

## Decisions

### D1: Register `.txt` for `tsv`

Add `.txt` to the `tsv` registration. No new format name: `-Format tsv`
already describes the result, and reports show `tsv`.

### D2: The guard applies only when the extension chose the format

The guard runs only if all hold: the extension is `.txt`, no `-Format` was
given, and no `-Delimiter` was given. It checks the header line (the line
chosen by `-HeaderRow` or the first non-empty line) with the same
quote-aware scan CSV delimiter detection already uses: no tab, but a comma
or semicolon outside quotes, fails with the new error
`TextFileNotTabDelimited`, which suggests `-Format csv` (or
`-Delimiter`). `-Format tsv` explicitly given skips the guard: the user
said what the file is.

Alternative: fall back to CSV detection silently. Rejected: the importer
does not guess formats elsewhere, and the user should know which format
was used; the error costs one option to fix.

The guard runs in the source-info step, so it fails before connecting.

## Risks / Trade-offs

- [A tab-delimited file whose single column contains commas, for example
  `Name, first`] → it fails the guard; the message names `-Format tsv` as
  the way to confirm tab-delimited reading.
