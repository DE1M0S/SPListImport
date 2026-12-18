# HANDOFF: start here

> **Session protocol.** Every session starts by reading this file and ends
> by following [`SESSION_CLOSE.md`](SESSION_CLOSE.md). No session remembers
> the previous one. This repository is the only memory.

## What this repo is

**SPListImport** is an open-source (MIT) PowerShell 7 / PnP.PowerShell tool
for importing structured data into existing **SharePoint Online lists**:
XLSX/CSV/TSV in V1, JSON in V2, XML in V3. It is *schema-driven*: the target list's field types decide mapping, conversion
and validation. It creates items and, in the write modes `update` and
`upsert`, updates them; it never deletes. Dry run is the default.

## Where to start reading

1. [`../AGENTS.md`](../AGENTS.md): domain, stack, repo structure,
   generated vs. hand-authored files, language policy (everything in English).
2. **Current State** below, then [`../TODO.md`](../TODO.md) for the backlog.
3. [`../CONTRIBUTING.md`](../CONTRIBUTING.md): branches, commits, the
   "done" checklist, when an OpenSpec change is required.
4. Requirements: the active changes in [`../openspec/changes/`](../openspec/changes/)
   (`npx openspec list`). Living specs go to `../openspec/specs/` as changes
   are archived. The original German requirements (`req-de.md`) were deleted
   once fully covered. Read them with `git show 7337795:req-de.md`.
5. [`SESSION_LOG.md`](SESSION_LOG.md): full detail behind any entry below.

Quick start: `nix develop && npm ci && pwsh ./build/Install-Dependencies.ps1 && pwsh ./build/Invoke-Checks.ps1`

## Current State

Newest first. Each entry is a compressed pointer into `SESSION_LOG.md`.

### 2026-12-17 (part 51): List creation proposed

- **Done:** proposed `add-list-creation` (CR: create a missing list, with
  offline type discovery from the source; `New-SPListDefinition`,
  `-CreateList`, `-ListDefinition`); then, by user decision, Choice
  detection with fill-in values. Details in SESSION_LOG part 51.
- **State of the tree:** `spec/propose-list-creation`, PR against `main`.
  The user merges.
- **Next session should:** settle the half-created list question (open
  explore topic), get the review of the remaining decisions in
  SESSION_LOG part 51, then apply `add-list-creation`. Tenant tests of
  the earlier changes are still pending.

### 2026-12-15 (part 50): List export implemented

- **Done:** applied `add-list-export` (15 of 16 tasks): `Export-SPListData`
  with `src/Export/`, round trip proven by unit tests for CSV, XLSX and
  JSON. Details in SESSION_LOG part 50.
- **State of the tree:** `feat/list-export`, PR against `main`. The user
  merges.
- **Next session should:** have the user run
  `tests/Integration/ListExport.Tests.ps1` (with the other pending tenant
  tests), then archive `add-list-export`. The ShareGate import change
  still waits for a sample export file.

### 2026-12-15 (part 49): List export proposed

- **Done:** proposed `add-list-export` (`Export-SPListData`, round-trip
  value forms, CSV/XLSX/JSON, `-Fields`/`-View`). Details in SESSION_LOG
  part 49.
- **State of the tree:** `spec/propose-list-export`, PR #57 against
  `main` (rebased after #56 was merged). The user merges.
- **Next session should:** apply `add-list-export`. A ShareGate import
  change waits for a sample export file from the user (format unknown).

### 2026-12-15 (part 48): Import result details implemented

- **Done:** applied `add-import-result-details` (`-IncludeDetails`:
  mapping, target fields and records in the result). Details in
  SESSION_LOG part 48.
- **State of the tree:** `feat/import-result-details`, PR against `main`.
  The user merges.
- **Next session should:** start `add-gui` (spike 1.1 needs Windows); run
  the pending tenant integration tests so the archive chain can start.

### 2026-12-14 (part 47): SharePoint export values implemented

- **Done:** applied `add-sharepoint-export-values` (all 8 tasks; opt-in
  `-SharePointExportValues`). Details in SESSION_LOG part 47.
- **State of the tree:** `feat/sharepoint-export-values`, PR against
  `main`. The user merges.
- **Next session should:** archive it after `add-field-resolvers`; have the
  user rerun the dry run with `-ResolveUserDisplayNames
  -SharePointExportValues` and run the pending tenant integration tests.

### 2026-12-14 (part 46): SharePoint export values proposed

- **Done:** proposed `add-sharepoint-export-values` (opt-in
  `-SharePointExportValues`: `Label;#ID` lookups → labels, `;#` delimiter,
  edge trimming of Text). Details in SESSION_LOG part 46.
- **State of the tree:** `spec/propose-sharepoint-export-values`, PR
  against `main`. The user merges.
- **Next session should:** apply it (no tenant needed); get the user's
  dry-run result with `-ResolveUserDisplayNames` and run the pending
  integration tests on the tenant.

### 2026-12-14 (part 45): Display-name resolution implemented

- **Done:** applied `add-user-display-name-resolution` (opt-in
  `-ResolveUserDisplayNames`; exact names in site users and directory;
  counts-only report note). Task 4.1 (integration test) is written, not
  run. Details in SESSION_LOG part 45.
- **State of the tree:** `feat/user-display-names`, PR against `main`.
  The user merges.
- **Next session should:** have the user rerun the dry run with
  `-ResolveUserDisplayNames` (after installing PnP.PowerShell 3.5.0) and
  run task 4.1 on the tenant; propose `add-sharepoint-export-values`.

### 2026-12-14 (part 44): Loading without the manifest

- **Done:** importing `SPListImport.psm1` directly skipped the required
  modules, which broke XLSX reading. The module now checks and loads them
  itself, or names what is missing. Details in SESSION_LOG part 44.
- **State of the tree:** `fix/load-without-manifest`, PR against `main`.
  The user merges.
- **Next session should:** get the `.xlsx` rerun result; apply
  `add-user-display-name-resolution` (the user's migration needs it).

### 2026-12-14 (part 43): Display-name resolution proposed

- **Done:** proposed `add-user-display-name-resolution` (opt-in; exact
  match in site users and directory; ambiguity is an error; counts-only
  report note). Details in SESSION_LOG part 43.
- **State of the tree:** `spec/propose-user-display-names`, PR against
  `main`. The user merges.
- **Next session should:** apply it (no tenant needed except task 4.1).
  `add-import-result-details` is also ready to apply; ask the user which
  comes first (the migration needs the display names).

### 2026-12-14 (part 42): Dry-run analysis and XLSX diagnostics

- **Done:** term loading was confirmed on the tenant, and the first full
  dry run was analysed (1341/1355 invalid; main causes: person display
  names and non-ISO dates). `SourceUnreadable` for `.xlsx` now names the
  reason (encrypted, `.xls`, HTML/XML, damaged). Details in SESSION_LOG
  part 42.
- **State of the tree:** `fix/xlsx-unreadable-diagnostics`, PR against
  `main`. The user merges.
- **Next session should:** get the user's `.xlsx` rerun result and the
  decision on person display names. Then apply `add-import-result-details`.

### 2026-12-14 (part 41): Terms read level by level

- **Done:** the tenant rerun showed `Get-PnPTerm -IncludeChildTerms` failing
  server-side (index error, not permissions). Terms are now read by term
  set ID with CSOM, one level at a time; `Get-PnPTerm` is the fallback.
  Details in SESSION_LOG part 41.
- **State of the tree:** `fix/term-tree-loading`, PR against `main`. The
  user merges.
- **Next session should:** get the user's rerun result. Then apply
  `add-import-result-details` (part 39).

### 2026-12-14 (part 40): Term set lookup diagnostics

- **Done:** first real-tenant run by the user hit `TermSetUnavailable`
  (server-side index error). The term set lookup now goes direct by ID,
  falls back to a per-group search that skips unreadable groups, and names
  every failed step (`-Verbose` for full exceptions). Details in
  SESSION_LOG part 40.
- **State of the tree:** `fix/term-set-lookup` (PR #48), rebased onto
  `main` after PR #47 (part 39, GUI proposals) was merged. The user merges.
- **Next session should:** get the user's `-Verbose` rerun output and
  confirm the cause. Then apply `add-import-result-details` (part 39).

### 2026-12-14 (part 39): Result details and GUI proposed

- **Done:** after an explore session on the Phase 4 GUI, proposed
  `add-import-result-details` (`-IncludeDetails`: mapping, target fields
  and records in the result) and `add-gui` (Windows-only WPF profile editor
  and dry-run viewer in a separate module). Details in SESSION_LOG part 39.
- **State of the tree:** `spec/propose-gui`, PR against `main`. The user
  merges.
- **Next session should:** after the merge, apply
  `add-import-result-details` (4 tasks, no tenant needed). Then `add-gui`,
  whose spike (task 1.1) must run on the user's Windows machine first.

### 2026-12-13 (part 38): Edit permission check implemented

- **Done:** applied `add-edit-permission-check`, 5/5 tasks: the schema
  stage checks the permissions of the write mode
  (`SPListImport.EditPermissionMissing`); `update` no longer needs *Add
  Items*. Pester 1015 passed. Details in SESSION_LOG part 38.
- **State of the tree:** `feat/edit-permission-check`, PR against `main`.
  The user merges.
- **Next session should:** nothing to archive (all waits for the tenant).
  The tenant step (TODO P1), or a "Later" item the user scopes (REST/SQL
  source, GUI).

### 2026-12-13 (part 37): Edit permission check proposed

- **Done:** proposed `add-edit-permission-check` (user choice): check
  *Edit Items* before an `update`/`upsert` run; `update` no longer needs
  *Add Items*. Details in SESSION_LOG part 37.
- **State of the tree:** `spec/propose-edit-permission-check`, PR against
  `main`. The user merges.
- **Next session should:** after the merge, apply it (5 tasks, no tenant
  needed). Archive only after `add-sharepoint-connection-and-schema-discovery`
  and `add-upsert`.

### 2026-12-13 (part 36): Upsert implemented

- **Done:** applied `add-upsert`, 17/17 tasks (`-WriteMode`/`-KeyFields`,
  `Updated`/`Unchanged`, `reportVersion` 2, `<runId>.updates.csv`, resume
  keeps the write mode; safety convention reworded). Integration test
  `ItemUpdate.Tests.ps1` written, not run. Pester 1008 passed. Details in
  SESSION_LOG part 36.
- **State of the tree:** `feat/add-upsert`, PR against `main`. The user
  merges.
- **Next session should:** do not archive `add-upsert` (waits for the
  tenant and five other archives). Ask the user whether an update run
  should check *Edit Items* in advance. Otherwise the tenant step (TODO P1)
  or a "Later" item the user scopes.

### 2026-12-13 (part 35): Upsert proposed

- **Done:** proposed `add-upsert` interactively: `writeMode`
  insert/update/upsert, `keyFields`, `Updated`/`Unchanged`, updates file;
  "Insert only" rewritten as "Writes limited to the write mode" (user
  decision). Details in SESSION_LOG part 35.
- **State of the tree:** `spec/propose-upsert`, PR against `main`. The
  user merges.
- **Next session should:** after the merge, apply `add-upsert` (17 tasks;
  task 6.1 rewords AGENTS.md and `openspec/config.yaml`). Archive only
  after the five changes it modifies are archived (tenant needed).

### 2026-12-13 (part 34): Integration test list setup script

- **Done:** `tests/Integration/Initialize-TestList.ps1` builds the
  integration test lists (idempotent, `-WhatIf`), with 7 mocked unit tests.
  Pester 950 passed. Details in SESSION_LOG part 34.
- **State of the tree:** `chore/integration-test-list-setup`, PR against
  `main`. The user merges.
- **Next session should:** the tenant step (TODO P1): run the setup
  script, then the integration tests, then archive in dependency order.
  Otherwise a "Later" item the user scopes (GUI, REST/SQL source, upsert).

### 2026-12-13 (part 33): National clouds implemented

- **Done:** applied `add-national-cloud-support`, 4/4 tasks (GCC High,
  DoD, China; cloud from the site host; `-AzureEnvironment` on sign-in).
  Pester 943 passed. Details in SESSION_LOG part 33.
- **State of the tree:** `feat/add-national-cloud-support`, PR against
  `main`. The user merges.
- **Next session should:** after the merge, leave the change active until
  `add-sharepoint-connection-and-schema-discovery` is archived (tenant
  needed). Then: tenant work (TODO P1) or a "Later" item the user picks.

### 2026-12-13 (part 32): National clouds proposed

- **Done:** proposed `add-national-cloud-support` (GCC High, DoD, China;
  cloud from the site host; PnP `-AzureEnvironment`). Details in
  SESSION_LOG part 32.
- **State of the tree:** `spec/propose-national-clouds`, PR against
  `main`. The user merges.
- **Next session should:** after the merge, apply
  `add-national-cloud-support`; archive it only after
  `add-sharepoint-connection-and-schema-discovery` (tenant needed).

### 2026-12-12 (part 31): Report retention implemented

- **Done:** archived `add-profile-connection-settings`; applied
  `add-report-retention`, 5/5 tasks (`-ReportRetentionDays` /
  `-ReportRetentionRuns`, opt-in). Pester 919 passed. Details in
  SESSION_LOG part 31.
- **State of the tree:** `feat/add-report-retention` (archive commit +
  feature commit), PR against `main`. The user merges.
- **Next session should:** after the merge, leave `add-report-retention`
  active until `add-import-reporting` is archived (tenant needed). All four
  "Later" changes are implemented; what remains is the tenant-dependent
  integration tests and archives (TODO P1), or new work from the user.

### 2026-12-12 (part 30): Profile connection settings implemented

- **Done:** archived `add-suggestion-threshold-option`; applied
  `add-profile-connection-settings`, 8/8 tasks (profile `schemaVersion` 2
  with a non-secret `connection` object; `-SaveProfile` writes it).
  Pester 896 passed. Details in SESSION_LOG part 30.
- **State of the tree:** `feat/add-profile-connection-settings` (archive
  commit + feature commit), PR against `main`. The user merges.
- **Next session should:** after the merge, archive the change, then apply
  `add-report-retention` (archive that one only after
  `add-import-reporting`).

### 2026-12-12 (part 29): Suggestion threshold implemented

- **Done:** archived `add-txt-as-tsv-default`; applied
  `add-suggestion-threshold-option`, 4/4 tasks (`-SuggestionThreshold`
  50-100, default 75). Pester 873 passed. Details in SESSION_LOG part 29.
- **State of the tree:** `feat/add-suggestion-threshold-option` (archive
  commit + feature commit), PR against `main`. The user merges.
- **Next session should:** after the merge, archive the change, then apply
  `add-profile-connection-settings` (TODO P2 order).

### 2026-12-12 (part 28): .txt read as TSV implemented

- **Done:** `add-txt-as-tsv-default` applied, 4/4 tasks: `.txt` → `tsv`,
  with the `TextFileNotTabDelimited` guard for comma/semicolon headers.
  Pester 864 passed. Details in SESSION_LOG part 28.
- **State of the tree:** `feat/add-txt-as-tsv-default`, PR against `main`.
  The user merges.
- **Next session should:** after the merge, archive the change (no tenant
  needed), then apply `add-suggestion-threshold-option` (TODO P2 order).

### 2026-12-12 (part 27): Four "Later" changes proposed

- **Done:** proposed `add-profile-connection-settings`,
  `add-suggestion-threshold-option`, `add-report-retention` and
  `add-txt-as-tsv-default` (planning only). User decisions in SESSION_LOG
  part 27.
- **State of the tree:** `spec/propose-later-backlog`, PR against `main`.
  The user merges.
- **Next session should:** apply them one at a time when the user asks
  (`/openspec-apply-change <name>`), smallest first as listed in `TODO.md`;
  with the tenant, the integration tests and the waiting archives.

### 2026-12-12 (part 26): Nested field paths archived

- **Done:** `add-nested-field-paths` archived to
  `openspec/changes/archive/2026-12-12-add-nested-field-paths/`; main specs
  `json-source`, `xml-source` and `source-adapters` updated (+9, ~3, -2).
  Details in SESSION_LOG part 26.
- **State of the tree:** `chore/archive-add-nested-field-paths`, PR against
  `main`. The user merges.
- **Next session should:** with the tenant, run the integration tests and
  the waiting archives; without it, ask the user which "Later" idea to
  propose next (TODO P2).

### 2026-12-11 (part 25): Nested field paths implemented

- **Done:** `add-nested-field-paths` applied, 11/11 tasks. JSON objects and
  XML elements below a record are path fields (`owner.mail`, `owner.@id`);
  arrays of objects, repeated nested elements and mixed content stay
  skipped. Benchmark: nested JSON 170 records/s against 175 flat. Pester
  853 passed. Details in SESSION_LOG part 25.
- **State of the tree:** `feat/add-nested-field-paths`, PR against `main`.
  The user merges.
- **Next session should:** after the merge, archive the change
  (`/openspec-archive-change add-nested-field-paths`, no tenant needed);
  then, with the tenant, the integration tests and the waiting archives, or
  without it, ask the user which "Later" idea to propose next (TODO P2).

### 2026-12-11 (part 24): Nested field paths proposed

- **Done:** `add-nested-field-paths` proposed (planning only). User
  decisions: auto-flatten, dot paths for JSON and XML. Details in
  SESSION_LOG part 24.
- **State of the tree:** `spec/add-nested-field-paths`, PR against `main`.
  The user merges.
- **Next session should:** apply `add-nested-field-paths` once the user asks
  (`/openspec-apply-change`); with the tenant, the integration tests and the
  waiting archives.

### 2026-12-11 (part 23): XML source archived

- **Done:** `add-xml-source-adapter` archived; new main spec
  `openspec/specs/xml-source/spec.md`. V1, V2 (JSON) and V3 (XML) are
  implemented.
- **State of the tree:** `chore/archive-add-xml-source-adapter`, PR against
  `main`. The user merges.
- **Next session should:**
  - with the tenant: all integration tests and the waiting archives
    (schema discovery, field resolvers, record validation, execution +
    reporting, safety, import-resume), plus the `Invoke-PnPBatch` ID spike;
  - without it: ask the user which "Later (no CR yet)" idea to propose next
    (TODO P2), since no tenant-free change is left.

### 2026-12-11 (part 22): XML source implemented

- **Done:** `add-xml-source-adapter` 10/10 (V3): `.xml` sources, secure
  parsing, `-RecordPath export/projects/project`, repeated elements as
  lists, nested elements skipped and reported. Details in SESSION_LOG part
  22 and design D6.
- **Open:** nothing for this change; it needs no tenant, so archive it after
  the merge. PR #29 (JSON archive) must be merged first: this branch builds
  on it.
- **State of the tree:** `feat/add-xml-source-adapter`, PR against `main`.
  The user merges.
- **Next session should:**
  - archive `add-xml-source-adapter`;
  - with the tenant: all integration tests and the waiting archives
    (schema discovery, field resolvers, record validation, execution +
    reporting, safety, import-resume). No tenant-free change is left in the
    backlog; the "Later (no CR yet)" list needs new proposals.

### 2026-12-11 (part 21): JSON source archived

- **Done:** `add-json-source-adapter` archived; new main spec
  `openspec/specs/json-source/spec.md`.
- **State of the tree:** `chore/archive-add-json-source-adapter`, PR against
  `main`. The user merges.
- **Next session should:**
  - with the tenant: all integration tests and the waiting archives;
  - without it: the XML source adapter (`add-xml-source-adapter`, V3). Its
    task list predates V1 and JSON: re-check it against the current specs
    (record-path syntax, the `Details.skippedNested` hook) before starting.

### 2026-12-11 (part 20): JSON source implemented

- **Done:** `add-json-source-adapter` 10/10 (V2): `.json` sources with
  `-RecordPath`, list values, nested content skipped and reported. Details
  in SESSION_LOG part 20 and design D6.
- **Open:** nothing for this change; it needs no tenant, so archive it after
  the merge.
- **State of the tree:** `feat/add-json-source-adapter`, PR against `main`.
  The user merges.
- **Next session should:**
  - archive `add-json-source-adapter`;
  - with the tenant: all integration tests and the waiting archives;
  - without it: the XML source adapter (`add-xml-source-adapter`, V3), which
    reuses the record-path option and the nested-content hook.

### 2026-12-11 (part 19): -WhatIf noise fixed

- **Done:** the last four `ForEach-Object <Member>` calls in `src` use the
  script block form; `tests/Unit/Safety/WhatIfOutput.Tests.ps1` guards it
  with an AST scan. Details in SESSION_LOG part 19.
- **State of the tree:** `fix/whatif-member-noise`, PR against `main`. The
  user merges.
- **Next session should:**
  - with the tenant: all integration tests and the waiting archives;
  - without it: the JSON source adapter (`add-json-source-adapter`, V2).

### 2026-12-11 (part 18): Mapping assistance archived

- **Done:** `add-mapping-assistance` archived; new main spec
  `openspec/specs/mapping-assistance/spec.md`. Phase 3 has no open change
  left apart from `add-import-resume`, which waits for its integration test.
- **State of the tree:** `chore/archive-add-mapping-assistance`, PR against
  `main`. The user merges.
- **Next session should:**
  - with the tenant: all integration tests and the waiting archives;
  - without it: the `-WhatIf` cleanup (TODO P2) or the JSON source adapter
    (`add-json-source-adapter`), as the user chooses.

### 2026-12-11 (part 17): Mapping assistance implemented

- **Done:** `add-mapping-assistance` 13/13: suggestions, `-InteractiveMapping`,
  `-Preview`/`-PreviewCount`, `-SaveProfile`. No reserved parameters remain.
  Details in SESSION_LOG part 17 and design D6.
- **Open:** nothing for this change; it needs no tenant, so archive it after
  the merge. New TODO item: `-WhatIf` noise from `ForEach-Object <Member>`.
- **State of the tree:** `feat/add-mapping-assistance`, PR against `main`.
  The user merges.
- **Next session should:**
  - archive `add-mapping-assistance`;
  - with the tenant: all integration tests and the waiting archives;
  - without it: the `-WhatIf` cleanup or the JSON source adapter, as the
    user chooses.

### 2026-12-11 (part 16): Import resume implemented

- **Done:** `add-import-resume` 11/12.
  - `-ResumeFrom` and `-IncludeUnknown` work; a corrected failed-records
    file re-imports cleanly.
  - Benchmark `build/Measure-Import.ps1`, baseline 220 records/s (see
    SESSION_LOG part 16).
  - Implementation decisions are in design D7.
- **Open:** task 5.2, the integration test
  `tests/Integration/ImportResume.Tests.ps1`. It is written and needs the
  test tenant. Archive after it has run.
- **State of the tree:** `feat/add-import-resume`, PR against `main`. The
  user merges.
- **Next session should:**
  - with the tenant: all integration tests and the waiting archives (now
    including this change);
  - without it: `add-mapping-assistance` or the JSON source adapter, as the
    user chooses.

### 2026-12-11 (part 15): Minimum-pwsh change archived

- **Done:** `raise-minimum-powershell-version` archived; `import-command`
  has "Supported PowerShell versions".
- **State of the tree:** `chore/archive-raise-minimum-powershell-version`,
  PR against `main`. The user merges.
- **Next session should:** with the tenant: integration tests and the
  waiting archives (schema discovery, field resolvers, record validation,
  execution + reporting, safety). Without it: a Phase 3 change
  (`add-mapping-assistance` or `add-import-resume`) or the JSON source
  adapter (V2), as the user chooses.

### 2026-12-11 (part 14): Minimum PowerShell 7.4.6

- **Done:** `raise-minimum-powershell-version` 8/8: the manifest requires
  7.4.6; Invoke-Checks stops early below it. `#Requires` can't express a
  patch level (it stays at 7.4 with a comment).
- **State of the tree:** `spec/raise-minimum-powershell-version`, PR against
  `main`. The user merges.
- **Next session should:** archive this change (sync `import-command`; no
  tenant needed); with the tenant: integration tests and the waiting
  archives (schema discovery, field resolvers, record validation,
  execution + reporting, safety).

### 2026-12-11 (part 13): reject-unimplemented-parameters archived

- **Done:** archived to `openspec/changes/archive/2026-12-11-reject-unimplemented-parameters/`;
  `import-command` spec has the two reserved-parameter requirements.
  `docs/import-execution.md` now says not-attempted records are
  `NotProcessed` in the report.
- **State of the tree:** `chore/archive-reject-unimplemented-parameters`,
  PR against `main`. The user merges.
- **Next session should:** propose the OpenSpec change that raises the
  minimum PowerShell to 7.4.6 (TODO P1); with the tenant: integration tests
  and the waiting archives (schema discovery, field resolvers, record
  validation, execution + reporting, safety).

### 2026-12-11 (part 12): Reserved parameters rejected

- **Done:** `reject-unimplemented-parameters` 6/6: the five Phase 3
  parameters stop the run with `SPListImport.ParameterNotImplemented`
  before anything is read. Needs no tenant run, so it can be archived after
  the merge.
- **State of the tree:** `feat/reject-unimplemented-parameters`, PR against
  `main`. The user merges.
- **Next session should:** archive this change (sync `import-command`);
  then the minimum-pwsh OpenSpec change (7.4.6); with the tenant:
  integration tests and the waiting archives.

### 2026-12-11 (part 11): User guide in the README

- **Done:** `README.md` is now a user guide (install, app registration,
  first import step by step, common tasks, results, troubleshooting).
- **Found:** the Phase 3 parameters are accepted but ignored (TODO P1:
  reject them until implemented).
- **State of the tree:** `docs/user-guide`, stacked on #18; PR against
  `main`. Merge #18 first.
- **Next session should:** the reserved-parameter item, then the
  minimum-pwsh OpenSpec change; with the tenant: integration tests and
  archives.

### 2026-12-11 (part 10): JsonSchema.Net spike

- **Done:** the profile validator works on pwsh 7.4.6 (JsonSchema.Net
  7.0.4); CI job `oldest-pwsh` keeps testing it. pwsh 7.4.0-7.4.5 bundle
  JsonSchema.Net 5.x and are untested.
- **Next:** OpenSpec change raising the minimum to 7.4.6 (TODO P1). The
  user asked for a user guide in the README (separate PR).

### 2026-12-10 (part 9): CI

- **Done:** `.github/workflows/checks.yml` runs `build/Invoke-Checks.ps1`
  in the Nix dev shell on PRs and pushes to `main`. Documented in
  `AGENTS.md` and `CONTRIBUTING.md`.
- **State of the tree:** branch `chore/ci`, pushed, with a PR against
  `main`. The user merges.
- **Next session should:**
  1. With the tenant: run `tests/Integration/` (see its README), do
     execution task 1.1, then archive schema discovery, field resolvers,
     record validation, import execution + import reporting, import safety.
  2. Without the tenant: Phase 3 (`add-mapping-assistance`,
     `add-import-resume`) or the JsonSchema.Net spike. Ask the user which.

### 2026-12-10 (part 8): Import safety guarantees

- **Done:** `add-import-safety-guarantees` is at 10/11 tasks: architecture
  test against changing PnP calls, confirmation states existing items,
  profile `execute`/secret keys, attachments refusal messages, `usersAdded`
  in the report, `docs/safety.md`. **Every V1 change is now implemented.**
- **Flagged:** the library scenario was reworded (stage order reads the
  source before the list); D4 templates superseded by reporting D5.
- **Open:** task 5.1 (`tests/Integration/ImportSafety.Tests.ps1`, written,
  not run; adds 20 items).
- **State of the tree:** branch `feat/import-safety`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. With the tenant: run `tests/Integration/` (see its README), do
     execution task 1.1, then archive schema discovery, field resolvers,
     record validation, import execution + import reporting, import safety.
  2. Without the tenant: CI (`build/Invoke-Checks.ps1` in GitHub Actions),
     or Phase 3 (`add-mapping-assistance`, `add-import-resume`). Ask the
     user which.

### 2026-12-10 (part 7): Import reporting

- **Done:** `add-import-reporting` is at 13/13 tasks: JSON/CSV/XLSX reports
  for every run (also aborted), run IDs, crash journal, privacy opt-in,
  `docs/reports.md`. No stub is left: the V1 pipeline runs end to end, and
  `tests/Unit/EndToEnd.Tests.ps1` runs.
- **Flagged:** two requirements reworded (failed-records file keeps source
  values as the one exception; dry-run converted values only with
  `-IncludeValuesInReport`). One of them is in the execution change's
  dry-run spec, so archive execution and reporting together.
- **State of the tree:** branch `feat/import-reporting`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. Start `add-import-safety-guarantees` on a new branch from `main`.
  2. When the tenant is available: run `tests/Integration/`, do execution
     task 1.1, and archive schema discovery, field resolvers, record
     validation, import execution and (after it) import reporting.

### 2026-12-10 (part 6): Dry run and import execution

- **Done:** `add-dry-run-and-import-execution` is at 10/12 tasks: the writer
  (`Add-PnPListItem` only, batches, Created/Failed/Unknown, Unknown never
  retried, `continueOnError`), the failed-records CSV, the dry-run output
  (`Context.Output`), `docs/import-execution.md`. The pipeline now runs end
  to end except `Write-ImportReport` (`StageNotImplemented`), in both modes.
- **Flagged:** `ConvertFrom-Json` rejects SharePoint item JSON (duplicate
  `Id`/`ID`); the writer uses `System.Text.Json`.
- **Open:** task 1.1 (tenant spike on `Invoke-PnPBatch -Details`) and 5.1
  (`tests/Integration/ImportExecution.Tests.ps1`, written, not run; it adds
  items to the test list).
- **State of the tree:** branch `feat/import-execution`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. Start `add-import-reporting` on a new branch from `main`. It replaces
     the last stub, uses `Context.Output`, lists `Context.UserAdditions`,
     and must reconcile its failed-records output with
     `Write-ImportFailedRecord`.
  2. When the tenant is available: run `tests/Integration/`, do task 1.1,
     and archive schema discovery, field resolvers, record validation and
     import execution.

### 2026-12-10 (part 5): Record validation

- **Done:** `add-record-validation` is at 8/9 tasks: `Test-ImportRecord`
  sets Empty/Valid/Invalid with complete issue lists, unique values (source
  and list), opt-in duplicate warnings. `docs/validation.md`. The pipeline
  now stops at `Write-ImportReport` in a dry run and `Write-ImportRecord`
  with `-Execute` (both `StageNotImplemented`).
- **Flagged:** the requirement "Required fields must be mapped" was reworded
  (dry run: `required-value-missing` on every record instead of a stop).
- **Open:** task 4.4 (integration test, needs the tenant and the unique
  test field `ItCode`).
- **State of the tree:** branch `feat/record-validation`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. Start `add-dry-run-and-import-execution` on a new branch from `main`.
     Its task 1.1 (tenant spike on `Invoke-PnPBatch -Details`) needs the
     tenant; check how far the rest can go without it.
  2. When the tenant is available: run `tests/Integration/` and archive the
     schema discovery, field resolver and record validation changes.

### 2026-12-10 (part 4): Field resolvers

- **Done:** `add-field-resolvers` is at 12/15 tasks: resolvers for people,
  lookup and managed metadata fields with a per-run cache, the real-import
  user ensure (`Complete-ImportUserResolution`), `docs/resolvers.md`. The
  pipeline still stops at `Test-ImportRecord` (`StageNotImplemented`).
- **Open:** tasks 2.5, 3.3, 4.3 (integration tests written in
  `tests/Integration/FieldResolvers.Tests.ps1`, not run). Archive the change
  only after they have run, like schema discovery.
- **State of the tree:** branch `feat/field-resolvers`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. Start `add-record-validation` on a new branch from `main`. It sets
     `Valid`/`Invalid`; `Complete-ImportUserResolution` relies on `Valid`.
  2. When the test tenant is available: run `tests/Integration/` and archive
     `add-sharepoint-connection-and-schema-discovery` and
     `add-field-resolvers`.
  3. `add-import-reporting` must list `Context.UserAdditions`.

### 2026-12-10 (part 3): Value conversion archived

- **Done:** `add-value-converters` is archived; the living spec
  `value-conversion` exists. Its "Unsupported field types" requirement was
  reworded to match column-mapping (the mapping stops the run; the
  conversion error is a safety net).
- **State of the tree:** branch `chore/archive-value-converters`, pushed,
  with a PR against `main`. The user merges.
- **Next session should:**
  1. Start `add-field-resolvers` (User, Lookup, Taxonomy) on a new branch
     from `main`: register with `Register-ImportValueConverter
     -RequiresConnection`; the settings carry the connection.
  2. Still open: the integration test of
     `add-sharepoint-connection-and-schema-discovery` (needs the tenant).

### 2026-12-10 (part 2): Value conversion

- **Done:** `add-value-converters` is at 12/12 tasks: converter registry,
  shared rules, converters for Text, Note, Number, Integer, Currency,
  Boolean, DateTime, Choice, MultiChoice and URL, and the conversion stage
  (`Record.Values`). `docs/conversion.md`. The pipeline now stops at
  `Test-ImportRecord` (still `StageNotImplemented`).
- **Flagged:** `unsupported-field-type` overlaps with column-mapping's
  `mapping-target-unsupported` (design.md implementation notes); decide at
  archive whether the spec scenario needs rewording.
- **State of the tree:** branch `feat/value-converters`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. After the merge, archive `add-value-converters` in its own PR.
  2. Then `add-field-resolvers` (User, Lookup, Taxonomy): register with
     `Register-ImportValueConverter -RequiresConnection`; the settings carry
     the connection.
  3. Still open: the integration test of
     `add-sharepoint-connection-and-schema-discovery` (needs the tenant).

### 2026-12-10: Column mapping archived

- **Done:** `add-column-mapping` is archived, and the living spec
  `column-mapping` now exists. Repaired three broken headings in
  `SESSION_LOG.md`.
- **State of the tree:** branch `chore/archive-column-mapping`, merged as
  PR #9.
- **Next session should:** start `add-value-converters` (TODO P1 step 6) on
  a new branch from `main`. Still open: the integration test of
  `add-sharepoint-connection-and-schema-discovery` (needs the tenant).

### 2026-12-09 (part 9): Column mapping

- **Done:**
  - `add-column-mapping` is at 11/11 tasks: automatic matching in three
    stages (internal name, display name, normalized name) over writable,
    supported fields; manual mappings to internal names; ambiguity and
    conflict warnings; duplicate-target and required-field checks; the
    dry-run mapping table. `docs/mapping.md`.
  - The mapping stage replaced its stub. The pipeline now stops at
    `ConvertTo-ImportValue` (still `StageNotImplemented`).
- **Decided during implementation** (design.md implementation notes):
  invalid manual mappings throw `MappingInvalid` in every run; coverage
  errors throw `MappingIncomplete` only with `-Execute`; ambiguous and
  conflict are warnings.
- **State of the tree:** branch `feat/column-mapping`, merged as PR #8.
- **Next session should:**
  1. After the merge, archive `add-column-mapping` in its own PR.
  2. Then `add-value-converters` (TODO P1 step 6). It reads
     `$Context.Mapping.Rows` and fills the converter registry from
     `src/Converters/ConverterRegistry.ps1`.
  3. Still open from part 8: the integration test of
     `add-sharepoint-connection-and-schema-discovery` (needs the tenant).

### 2026-12-09 (part 8): SharePoint connection and schema discovery

- **Done:**
  - `add-sharepoint-connection-and-schema-discovery` is at 13/14 tasks.
  - Connection resolution and reuse, list resolution, add-permission check,
    and plain field descriptors with exclusion rules.
  - Dry-run field overview and the site time zone mapping table (user
    decision: SharePoint has no Windows ID).
  - `docs/sharepoint-connection.md`.
- **Open:**
  - Task 3.1, the integration test, is written but has not run; it needs
    the test tenant and list (`tests/Integration/README.md`). Do not
    archive the change before it has run.
  - The time zone table has a few less certain entries (SESSION_LOG part 8).
- **State of the tree:** branch `feat/sharepoint-schema-discovery`, merged
  as PR #7.
- **Next session should:**
  1. After the merge, continue with `add-column-mapping` (TODO P1 step 5).
     It uses the descriptors from `$Context.Schema.Fields`.
  2. Once the test tenant exists, run the integration test and archive this
     change.

### 2026-12-09 (part 7): Import profiles archived

- **Done:** `add-import-profiles` is archived, and the living spec
  `import-profiles` now exists.
- **State of the tree:** branch `chore/archive-import-profiles`, pushed, with
  a PR against `main`.
- **Next session should:** after the merge, implement
  `add-sharepoint-connection-and-schema-discovery` (TODO P1 step 4).

### 2026-12-09 (part 6): Import profiles implemented

- **Done:**
  - `add-import-profiles` is complete (10/10 tasks): schema, two-layer
    validator, example profile, `docs/profiles.md`, and the profile check in
    `Invoke-Checks`.
  - Implementation notes are in that change's design.md.
- **State of the tree:** branch `feat/import-profiles`, pushed, with a PR
  against `main`. The user merges.
- **Next session should:**
  1. After the merge, archive `add-import-profiles`. It creates the living
     spec `import-profiles`.
  2. Continue with `add-sharepoint-connection-and-schema-discovery` (TODO P1
     step 4). Unit tests use the PnP mocks; real tenant tests need the
     integration environment from the user.

### 2026-12-09 (part 5): First three changes archived

- **Done:**
  - PR #2 and PR #3 are merged.
  - The skeleton, source-adapter architecture and tabular adapter changes
    are archived.
  - The first living specs exist in `openspec/specs/`: `import-command`,
    `source-adapters` and `tabular-sources`.
- **State of the tree:** branch `chore/archive-v1-foundation`, pushed, with a
  PR against `main`. The user merges.
- **Next session should:**
  1. Check whether that PR is merged.
  2. Implement `add-import-profiles` (TODO P1 step 3) with
     `/openspec-apply-change`.

### 2026-12-09 (part 4): Skeleton, report decisions, source adapters

- **Done:**
  - PR #1 merged.
  - `add-module-skeleton-and-import-command` is implemented (PR #2), with
    the logging and report decisions: plain streams, JSON and CSV always,
    `-XlsxReport`.
  - `add-source-adapter-architecture` and `add-tabular-source-adapters` are
    implemented (PR #3, stacked on #2).
  - Tabular design D1/D2/D5 were amended to match EPPlus and parser facts.
- **State of the tree:** branch `feat/source-adapters`, pushed. PR #3 targets
  `feat/module-skeleton`, and PR #2 targets `main`. Both are open; the user
  merges. All checks pass.
- **Open:** none of the three changes is archived yet. No integration test
  environment exists.
- **Next session should:**
  1. Check whether #2 and #3 are merged. Merge #2 first; GitHub then
     retargets #3 to `main`.
  2. Archive, in this order: skeleton → architecture → tabular.
  3. Continue with `add-import-profiles` (TODO P1 step 3).

### 2026-12-09 (part 3): Decisions confirmed, V2/V3 swapped, PR opened

- **Done:** the user answered all open questions (see the table in
  SESSION_LOG part 3). The answers confirm the sub-agents' cross-change
  decisions. **V2 is now JSON and V3 is XML**, updated in all changes and
  docs. The OpenSpec threshold and "no auto-commit tooling" are confirmed in
  CONTRIBUTING.md.
- **Open:** logging and report formats must be explored before
  `add-import-reporting` is implemented (TODO P0).
- **State of the tree:** branch `chore/project-conventions`, pushed, PR open
  against `main`. The user merges.
- **Next session should:** check whether the PR is merged (then `git switch
  main && git pull`, and delete the branch). Explore logging and report
  formats. Then run the `Invoke-PnPBatch -Details` spike and implement
  `add-module-skeleton-and-import-command`.

### 2026-12-09 (part 2): Scope widened; all requirements are now OpenSpec changes; req-de.md deleted

- **Done:** scope is now "structured data to SharePoint lists" (V1
  XLSX/CSV/TSV, V2 JSON, V3 XML). 16 change proposals cover all of req-de.md
  plus the new sources. All pass `--strict`, and no tasks are done yet (no
  product code). Four cross-change inconsistencies were fixed. req-de.md was
  deleted (user rule: delete once fully covered), and its references were
  updated.
- **State of the tree:** committed on branch `chore/project-conventions`
  (4 commits on top of `7337795`: dev env, generated files, `spec:` proposals
  plus the req-de.md removal, docs). Not pushed or merged yet.
- **Open, needs the user:** review the cross-change decisions (SESSION_LOG
  part 2, "Decisions to review"); confirm the OpenSpec threshold; commit
  strategy; auto-commit tooling.
- **Next session should:** settle the P0 items, merge/push the branch, run
  the `Invoke-PnPBatch -Details` spike, then implement in the order in
  TODO.md P1, starting with `add-module-skeleton-and-import-command`
  (`/openspec-apply-change`).

### 2026-12-09: Conventions and dev environment set up (no product code yet)

- **Done:** AGENTS.md/CLAUDE.md context; the memory files and close-out
  checklist; CONTRIBUTING.md (feature branches, Conventional Commits,
  verification checklist, OpenSpec threshold); OpenSpec 2.3.0 pinned and
  initialized (project-scoped skills); Nix flake (pwsh 7.6.9, Node 22.23.5);
  PS modules pinned in `build/dependencies.psd1` → `.modules/`;
  `build/Invoke-Checks.ps1` passes.
- **State of the tree:** everything is **uncommitted on `main`**, waiting for
  the user to review.
- **Deferred:** PSFramework adoption (later decided against in part 2); the
  profile JSON Schema (now a change in part 2); CI (TODO P1). Repowise was evaluated and not adopted, because it
  has no PowerShell support.
- **Open, needs the user:** confirm the OpenSpec threshold in
  CONTRIBUTING.md; commit strategy; whether any tool auto-commits; where
  `req-de.md` should live (superseded in part 2: deleted).
- **Next session should:** resolve the P0 items, then propose the baseline
  specs from `req-de.md` (`/openspec-propose`).
