# Design

## Context

`src/Reporting/ReportFiles.ps1` names every file of a run `<runId>.<kind>`
in the report directory, with run ID `yyyyMMddTHHmmssZ-xxxx` (UTC start time
plus four hex characters) and kinds `report.json`, `records.csv`,
`issues.csv`, `failed.csv`, `report.xlsx` and `journal.jsonl` (the resume
journal, written while the run executes). Files are created with
`CreateNew` and never overwritten. `Write-ImportReport`
(`src/Reporting/ReportStage.ps1`) writes the run's files at the end of
every run. `Import-SPListData` has `SupportsShouldProcess`.

Motivation: see proposal.md - Why. Requirements: the delta specs.

## Goals / Non-Goals

**Goals:**
- Deterministic, predictable selection that a user can check with
  `-WhatIf` before relying on it.
- No way for retention to touch anything but run files in the report
  directory.

**Non-Goals:**
- Cleanup without an import run (no cmdlet; user decision).
- Retention across several report directories.

## Decisions

### D1: Run ID as the only source of truth

Runs are found by matching file names against
`^(?<id>\d{8}T\d{6}Z-[0-9a-f]{4})\.(?<kind>[A-Za-z0-9.]+)$`
(case-insensitive hex) in the report directory, non-recursively, and
grouped by `id`. The start time is parsed from the ID with the invariant
culture as UTC. File times are not used: copying or restoring a report
directory changes them, and the run ID is what the report itself records.

Alternative: last-write time. Rejected for that reason.

### D2: Age relative to the current run's start

"Older than N days" means `currentRunStart - runStart > N * 24h`. Using the
current run's start (not "now") keeps one run's decision stable however
long it takes, and makes tests deterministic by injecting the start time.

### D3: Ordering for "keep N runs"

Runs are ordered by start time, then run ID (ordinal) as a tiebreak, so
two runs in the same second have a fixed order. The current run is always
one of the N kept, even if a clock change made an earlier run look newer.

### D4: Protected runs

The current run ID and, with `-ResumeFrom`, the run ID of the resumed
report (read from that report's `runId`, not its file name) are removed
from the candidates before selection. They still count toward "keep N
runs": a protected run occupies one of the N places, so with N = 1 and a
resume, the current run is kept, the resumed run is kept because it is
protected, and everything else goes.

### D5: Where it runs and how it removes

A new `Invoke-ImportReportRetention` in `src/Reporting/ReportRetention.ps1`
is called by the report stage after all of the run's files are closed,
also when the run failed (a failed run still writes its report). Each
selected run is one `ShouldProcess` call ("Remove report run <id> (n
files)"), so `-WhatIf` prints one line per run and `-Confirm` asks per run.
Files are removed with `Remove-Item -LiteralPath`. Errors become
`Write-Warning` and do not throw.

The import-level confirmation (`ConfirmImpact = 'High'`) is not reused
for retention: retention calls `ShouldProcess` with its own target and
action, so the real-import confirmation and the removal stay separate
decisions. In a non-interactive run (no `-Confirm`), `ConfirmImpact` of
the cmdlet would prompt for every removal; the retention call therefore
passes `-Confirm:$false` unless the user passed `-Confirm` explicitly, and
honors `-WhatIf` always.

### D6: Summary

The count of runs and files removed (or that would be) is written to the
Information stream with the tag `ReportRetention` after the report paths.
It is not written into the current run's report: that file is already
closed, and reopening it would break the never-overwrite rule.

## Risks / Trade-offs

- [Two jobs share one report directory and one removes the other's runs]
  → documented: use one report directory per recurring job; "keep N
  runs" counts all runs in the directory.
- [A long-running import elsewhere still writes its journal while another
  run removes it by age] → only with a maximum age shorter than that run's
  duration; documented. On Windows the open file fails to delete and
  gives a warning.
- [A user sets retention expecting it to delete reports in subfolders] →
  documented that only the directory itself is cleaned.
