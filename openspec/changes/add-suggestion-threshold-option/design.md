# Design

## Context

`src/Core/MappingAssistance.ps1` compares `Get-ImportNameSimilarity` (0..1)
against `$script:MappingSuggestionThreshold = 0.75`. The interactive dialog
and the warnings already show scores as whole percentages
(`[int] [Math]::Round($score * 100)`). Options follow the precedence
defaults <- profile <- bound parameters (`src/Core/Options.ps1`), and
option paths equal profile key paths.

## Goals / Non-Goals

**Goals:**
- One integer option with one meaning on the command line, in profiles
  and in the report.

**Non-Goals:**
- Per-field thresholds; a separate threshold for the short-name rule.

## Decisions

### D1: Integer percent, compared on the rounded score

The option is an integer percentage because that is what users see in the
dialog and in warnings ("94%"). The comparison uses the same rounding as
the display: a target is suggested if `[Math]::Round($score * 100)` is at
or above the threshold. So a target shown as "75%" is always suggested at
threshold 75, and never "75%" yet missing.

Alternative: a fraction 0..1 (`0.75`). Rejected: it differs from what is
displayed, and culture-dependent decimal separators on the command line
add a failure mode for no gain.

Note: the current code compares the raw score with 0.75, so a raw score of
0.746 (shown as "75%") is not suggested today. After this change it is.
The difference is at most half a percentage point at the boundary, and the
new rule is the one the display promises.

### D2: Range 50-100

Below 50 % nearly every pair of names of similar length matches, which
turns suggestions into noise. 100 means "only names equal after
normalization", which is useful to see near-exact matches the
deterministic mapping did not catch (for example, transliterations).

The range is enforced by `[ValidateRange(50, 100)]` on the parameter and by
`minimum`/`maximum` in the profile schema. Both run before any SharePoint
connection.

### D3: Option path `options.suggestionThreshold`

It sits in `options` with the other import options, so it is saved in the
report's effective options automatically. `-SaveProfile` does not write
`options` today and does not start to.

## Risks / Trade-offs

- [The boundary change in D1 adds a suggestion in rare cases] → documented
  in the changelog note; suggestions are never applied automatically, so
  the effect is one more warning at most.
