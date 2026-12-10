# Design

## Context

Inputs are the ordered source field names from `source-adapters` and the
field descriptors from `schema-discovery` (with `Writable`, `Supported`,
`Required`, `DefaultValue`). Manual mappings come from the profile
(`mapping`) and from the `-Mapping` parameter. The engine is pure: it does no
I/O and makes no SharePoint calls. Motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- Deterministic: the same inputs always produce the same mapping and the same
  report order.
- Explainable: every mapping row says which rule produced it.
- Implementation-independent rules (stated in the spec), so a C# port maps
  identically.

**Non-Goals:**

- Similarity-based matching (`mapping-assistance`).

## Decisions

### D1: Algorithm

```text
1. Apply manual mappings: parameter entries over profile entries, per source field
   -> validate targets (exists / writable / supported) -> run error on failure
2. For each remaining source field, in source order:
     stage 1: internal-name equality (OrdinalIgnoreCase)
     stage 2: display-name equality  (OrdinalIgnoreCase)
     stage 3: normalized equality
     first stage with >=1 candidate decides; >1 candidate -> ambiguous
3. Detect targets claimed by >1 automatic source -> unmap all of them (conflict)
4. Detect targets claimed by manual + automatic, or manual + manual -> run error
5. Coverage: unmapped sources (warning), required targets without mapping
   (error, or warning if DefaultValue set), unmapped writable targets (info)
```

Candidates are restricted to writable, supported targets *before* matching.
So a source column `Created` will not be ambiguous between the system field
and a custom field: the system field is simply not a candidate.

### D2: Normalization folds diacritics to the base letter (`ü` → `u`)

`String.Normalize(FormD)`, then remove the `NonSpacingMark` characters, then
`ß` → `ss`, then `ToLowerInvariant()`, then keep only `Char.IsLetterOrDigit`.
`_xHHHH_` escapes are decoded first with
`[System.Xml.XmlConvert]::DecodeName`, which is exactly the encoding
SharePoint uses for internal names.

Alternatives considered:

- **German transliteration (`ü` → `ue`)**: this matches German typing habits
  (`Faellig`), but it is language-specific. A French `é` has no such rule, and
  it would make `Muller`/`Müller` fail while making `Mueller`/`Müller` match.
  A deterministic, language-neutral rule is easier to explain and port.
- **Both foldings, either matches**: this doubles the ways two names can
  collide and makes ambiguity harder to predict.
- **No folding at all**: `Fällig`/`Fallig` exports from systems that strip
  diacritics would never match.

Cases the base-letter rule misses (`Faellig` vs `Fällig`) are exactly what
the fuzzy suggestions in `mapping-assistance` cover, with user confirmation.

### D3: Manual targets are internal names only

Display names can be renamed by list owners at any time, and internal names
cannot. Profiles therefore stay valid across renames, and a C# port
can use the same profiles. A display name given as a target is a run error
with a suggestion, not a silent fallback, because a silent fallback would
re-introduce the rename instability.

### D4: Conflicts among automatic matches unmap all parties

If `Due Date` and `due-date` both match `DueDate`, choosing one would be a
guess, and FR-04 says ambiguous columns are not imported automatically. Both
are reported, and the user resolves it with a manual mapping or `null`.

### D5: Required-field check is a run-level check

A required target with no mapping and no default makes *every* record fail
SharePoint's required check. Reporting it once at mapping level is clearer
than thousands of per-record errors. Per-record required checks on mapped but
empty values remain `record-validation`'s job.

### D6: Result object

The engine returns `{ Rows: [ { SourceField, TargetInternalName, Origin } ],
Issues: [ { Severity, Code, SourceField?, TargetField?, Message } ],
HasErrors }`. Issue codes: `mapping-target-not-found`,
`mapping-target-not-writable`, `mapping-target-unsupported`,
`mapping-target-display-name`, `mapping-duplicate-target`,
`mapping-ambiguous`, `mapping-conflict`, `mapping-source-missing`,
`unmapped-source-field`, `required-field-unmapped`. Optional target fields
without a mapping are not an issue: they appear only as unmapped rows in the
mapping table (detailed output). Issue severities are `Error` and `Warning`
only, as `import-reporting` defines.

## Risks / Trade-offs

- [A source with a field named like a hidden or read-only target (e.g. `ID`)
  produces no automatic match and only an "unmapped" warning] → intended. The
  warning text includes "a non-writable target with this name exists" so the
  user understands why.
- [Stage 3 can still match unintended pairs (`Owner-ID` vs `OwnerID`)] →
  every row shows its origin in the dry run, and `normalized` rows are
  visually marked for review.

## Migration Plan

None. This is greenfield code.

### Implementation notes (2026-12-09)

- **Files:** dot-sourced `.ps1` files like every other stage (module skeleton
  D1), not a separate `.psm1` module: `src/Core/MappingEngine.ps1` (the pure
  engine, `Invoke-ImportColumnMapping`) and `src/Core/MappingStage.ps1` (the
  pipeline stage `Invoke-ImportMapping` and the table formatter).
- **Inputs:** the read stage now stores the source's field names in
  `Context.SourceFields` (from `Get-<Format>SourceInfo`), so a source column
  that is empty in every record still takes part in the mapping. The engine
  falls back to the record field names when the list is empty.
- **Manual origin:** `Get-ImportOption` records per source field whether the
  mapping came from the profile or the parameter, in the read-only
  `run.mappingOrigin`. The table shows `profile` or `parameter` from it.
- **Two stop points:** errors in the manual mapping (target not found /
  display name / not writable / unsupported, duplicate target) throw
  `SPListImport.MappingInvalid` in every run, dry run included, before any
  conversion. Coverage errors (`required-field-unmapped` without a default)
  are shown in a dry run, so the whole picture is visible, and throw
  `SPListImport.MappingIncomplete` only when `-Execute` is set.
- **Severities:** `mapping-ambiguous` and `mapping-conflict` are warnings: the
  affected columns are left out, which is what FR-04 requires, and the run
  goes on. D1 step 5's "unmapped writable targets (info)" are table rows with
  origin `unmapped`, not issues, as D6 says.
- **Origins:** besides `internal name`, `display name`, `normalized name`,
  `profile`, `parameter` and `ignored`, the table uses `ambiguous`,
  `conflict` and `unmapped`, so every row says why it has or lacks a target.
  Rows also carry `TargetDisplayName` and `TargetType` for the table.
- **Determinism:** descriptors are sorted by internal name (ordinal) before
  matching, and issue groups are sorted the same way; a test shuffles the
  descriptors and compares the full result.
