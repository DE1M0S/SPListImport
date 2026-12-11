# Design

## Context

`column-mapping` produces a deterministic result with `mapping-ambiguous`
and `unmapped-source-field` issues. This change consumes those issues and
produces *manual* mappings, which are fed back through the same
manual-mapping path as `-Mapping`, so all validation rules of `column-mapping`
apply unchanged. Motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- Useful suggestions for typos, abbreviations and transliterations.
- A dialog that can be tested without a real console.
- One code path for preview and dry-run conversion (no second converter).

**Non-Goals:**

- A tunable threshold per run (a fixed default first; see Open Questions).
- Semantic matching (synonyms, translations such as `Fällig` ↔ `Due`).

## Decisions

### D1: Similarity = max of two normalized Levenshtein ratios

For each source/target pair, compare the source name with the target's
display name and with its decoded internal name. Each comparison uses two
normalizations:

1. the `column-mapping` normalization (diacritics folded to the base letter),
2. a transliteration variant where `ä/ö/ü` → `ae/oe/ue` and `ß` → `ss`,
   applied to both sides.

Score = `1 - levenshtein(a, b) / max(len(a), len(b))`, taking the maximum
over all combinations. If the transliteration variants are equal, the score
is defined as 1.0 (top rank). Threshold: **0.75**. At most three suggestions,
sorted by score descending and then by target display name.

Rejected alternatives: Jaro-Winkler (it favors shared prefixes, which is
weaker for `Proj. Lead` vs `Project Lead`), token-set ratios (too eager on
short names like `ID`), and external libraries (no new dependency for ~30
lines of code).

### D2: Dialog with an injectable prompt

The dialog logic is a pure function over (unresolved fields, candidates,
suggestions) and calls a `-PromptFunction` scriptblock for each decision.
Production passes a `Read-Host`/`$Host.UI.PromptForChoice`-based prompt, and
tests pass a scripted one. The non-interactive check uses
`[Environment]::UserInteractive` plus the `-NonInteractive` command-line flag
(`[Environment]::GetCommandLineArgs()`), and fails early as the spec requires.

### D3: Confirmed choices become origin `interactive` manual mappings

They are merged with the precedence parameter > interactive > profile, so a
mapping passed on the command line is never overridden by an interactive
answer, and the user is not asked about fields that the parameter already
maps.

### D4: Preview reuses the dry-run pipeline

The preview takes the first N records (after empty-record skipping) from the
same mapping → conversion → validation path the dry run uses, and renders
them as a table (one row per record, one column per target internal name,
values truncated to 40 characters, invalid cells marked `!` with the issue
listed below the table). There is no separate conversion code. The preview
inherits the dry run's no-write guarantee.

### D5: Saved profile content

It writes the profile format of `import-profiles` with only these keys:
`siteUrl`, `listName`, the source options actually used (`format`,
`worksheet`, `headerRow`, `delimiter`, `encoding`, `recordPath`) and
`mapping`. Ignored fields are written as `null`. It writes no auth keys
other than non-secret `clientId`/`tenant` if they were passed. The file is
written as UTF-8 without BOM, and `-SaveProfile` honors `-WhatIf` and
`-Confirm` for the overwrite.

### D6: Details settled during implementation (2026-12-11)

- **Code location:** `src/Core/MappingAssistance.ps1`, dot-sourced like the
  other stage files. The module has no nested `.psm1` files.
- **A third, word-preserving form for D1:** the letters-only normalization
  scores `Proj. Lead` against `Project Lead` at 0.73, below the threshold,
  although the proposal names it as a case to catch. So each name is also
  compared in a form that keeps word breaks (letters and digits, every other
  run of characters becomes one space). That gives `proj lead` against
  `project lead`, which scores 0.75. The score is still the maximum over all
  forms. Transliteration equality still gives 1.0.
- **`conflict` rows** (several automatic matches for one target) are
  unresolved too, so they get suggestions and dialog questions.
- **`-Preview` stays a switch.** A PowerShell parameter cannot take an
  optional value, so the count is a separate parameter, `-PreviewCount <n>`
  (1 to 1000, default 10). Both are command line only.
- **Preview output** is written to the information stream with
  `-InformationAction Continue`, so it is visible without extra switches and
  can still be redirected (`6>`). A cell whose field has an error shows `!`
  followed by the source value, and the issues are listed below the table.
- **Dialog answers:** accept suggestion *n*, choose another target from a
  numbered list, ignore the field, or ignore all remaining fields. The
  production prompt is `Read-ImportMappingDecision` (`$Host.UI`). Tests
  replace it with a scripted prompt.
- **Origins:** confirmed targets show `interactive`. Fields ignored in the
  dialog show `ignored (interactive)`. Fields ignored by a profile or
  parameter keep `ignored`.
- **Report:** suggestions go into an optional `mappingSuggestions` section
  and one note each. `options.mapping` in the report includes the
  interactive choices.
- **Saved profile (D5):** written after the mapping stage of any run, dry or
  real, once the mapping has no run errors. It is checked against the
  profile schema and rules before it is written. It contains `schemaVersion`,
  `siteUrl`, `listName`, the source options that are set, except `path`,
  and `mapping`. `clientId` and `tenant` are **not** written: the profile
  schema of `import-profiles` has no keys for them (connection settings
  wait for a later `schemaVersion`). A new file is created without a prompt
  (except under `-WhatIf`). An existing file is overwritten only after the
  ShouldProcess confirmation.
- **Non-interactive check (D2):** runs first in `Import-SPListData`, before
  the profile, the source or SharePoint is touched.

## Risks / Trade-offs

- [A 0.75 threshold suggests wrong fields for short names (`Name` vs `Lame`)]
  → acceptable, because suggestions are never applied without confirmation.
  Names shorter than 4 characters only get suggestions for an exact
  transliteration match.
- [A large target list with many unmapped fields makes the dialog long] →
  the dialog shows a progress count and an "ignore all remaining" option.
- [The preview converts records that need resolvers (users, lookups), which
  query SharePoint] → those are read-only queries, already done in the dry
  run, and share its caches.

## Migration Plan

None. This is greenfield code.

## Open Questions

- Expose the similarity threshold as an option? The default first, and an
  option can be added later without changing the suggestion semantics.
