# Session log

Full-detail chronological log, **newest entry first**. One dated heading
per session or continuation. Record decisions, the alternatives rejected
and why, user corrections, and the checks run with their results.
`docs/HANDOFF.md` § Current State is a compressed pointer into this file.

---

## 2026-12-17 (part 51): list creation proposed

### Done

- PR #58 (list export) was already merged by the user. Branched
  `spec/propose-list-creation` from `origin/main`.
- New change request from the user (in German, paraphrased): lists that do
  not exist shall be creatable; that needs a discovery of the data types in
  CSV, XLSX, etc. Proposed `add-list-creation`:
  - `source-type-discovery` (new): a stage after reading, never in the
    adapters (`source-adapters` "No type inference from text" stays). It
    tests every distinct non-empty value with the registered converters
    (design D1), so an inferred type always converts its own column.
    Precedence Number, Boolean, DateTime, URL, Text/Note; JSON/XML lists
    become MultiChoice (up to 100 distinct values). Strict: one misfit
    gives Text with a value-free near-miss note. Leading zeros stay Text;
    0/1 columns are Number.
  - `list-creation` (new): JSON list definition with
    `schemas/list-definition.schema.json`; offline command
    `New-SPListDefinition`; `Import-SPListData -CreateList` (opt-in) with
    optional `-ListDefinition`. The planned schema goes through
    `ConvertTo-ImportFieldDescriptor` (D4), so mapping, conversion and
    validation are unchanged and the dry run is exact. Creation after
    confirmation and only with at least one valid record; fields via
    generated field XML; schema read back and compared; on failure no item
    is written and nothing is deleted. `ManageLists` checked. An existing
    list is never changed, also with `-CreateList`.
  - Deltas: `import-safety` "Writes limited to the write mode" and
    "Confirmation before writing" (modified; based on `add-upsert`), and
    the snapshot integration test; `import-command` new requirement "List
    creation in the stage order".
- Decisions taken without asking (open for review in the PR):
  - Separate offline command for discovery instead of only a dry-run
    output: users review and edit the definition before anything is
    created. Rejected: a `-SaveListDefinition` switch on the import (needs
    a connection for an offline step).
  - `-ListDefinition` requires `-CreateList` (explicit opt-in).
  - Every created field is optional; `required`/`indexed` are left to a
    later definition version (open question in design.md).
  - Not inferred: Choice, Currency, User (declarable by hand); Lookup and
    managed metadata are not declarable at all.
  - No profile support for definitions: creation is a one-time step.
  - The example definition goes to `examples/`, not `profiles/`, so the
    profile check is not confused.
- First draft modified "Stage order" in `import-command`; the strict
  validator flagged it as over 500 characters, so it stays unchanged and a
  separate ADDED requirement carries the list creation step.

- Explore session afterwards, user decision on Choice detection: lists
  created this way receive repeated imports, so text columns with few,
  often repeated values are proposed as `Choice` **with fill-in values
  allowed** (option C of A never / B hint only / C detect + fill-in /
  D detect strict). Defaults proposed by Claude and captured with the
  user's OK: at least 20 non-empty values, at most 20 distinct, average
  5 per distinct value, single-line and at most 100 characters; grouping
  trimmed and case-insensitive (as the Choice converter matches), most
  frequent spelling, alphabetical order; `fillIn` key in the definition
  (default `true`); `-NoChoiceDetection`; note `discovery-choice-guessed`
  as the only hint for person or lookup columns. MultiChoice from
  JSON/XML lists follows the same grouping, order and fill-in (was: first
  appearance, no fill-in). MultiChoice from delimited CSV strings stays
  out of scope. Captured in both spec deltas, design D2a, proposal and
  tasks 1.3, 2.1, 3.1, 3.2, 4.1, 4.2, 5.1.
- Next explore topic agreed with the user: the half-created list (a rerun
  never adds missing fields).

### Checks run

- `npx openspec validate add-list-creation --strict`: valid (the info
  note that `import-safety` has no main spec yet is expected, as for
  `add-upsert`).
- `build/Invoke-Checks.ps1` not run: only OpenSpec artifacts and memory
  files changed; their validator (OpenSpec validate) ran.

## 2026-12-15 (part 50): list export implemented

### Done

- PR #57 (list export proposal) merged by the user after a rebase that
  resolved the session-doc conflict with #56. Nothing archivable.
- Applied `add-list-export` on `feat/list-export`, 15 of 16 tasks (4.4 is
  the integration test: written, needs the tenant):
  - `Export-SPListData` (second exported command) with checks before
    connecting: format, export path (missing directory, directory as
    path, existing file without `-Force`), SharePoint Online URL. The
    options object comes from `Get-ImportOption` with only the connection
    parameters, so `Connect-ImportTarget` is reused unchanged.
  - `Get-ImportTargetSchema -Purpose Export`: `ViewListItems` only, no
    field overview; the import path is unchanged.
  - `src/Export/`: fields and headers, item reading (all items or a view),
    formatter registry, file writers (temp file, then `File.Move`).
  - Small additions beyond the tasks, all within the spec: the site user's
    e-mail is preferred over the login name when the item value has no
    e-mail; terms use `Get-ImportTermSetTerm` (the import's reader with its
    fallbacks) instead of calling `Read-ImportTermSetTree` directly; an
    ambiguous display name in `-Fields` stops with
    `SPListImport.ExportFieldAmbiguous`.
  - Spec delta corrected: the requirement "File formats" asked for XLSX
    date cells, design D10 for text (a date cell has no time zone). The
    requirement now matches D10.
- Bugs found while testing:
  - `foreach ($column in $Column)` overwrote the parameter (PowerShell
    variable names are case-insensitive): from row 2 on only the last
    column was written. Loop variables now never reuse a parameter name
    (noted in `ExportFiles.ps1`).
  - `Get-ExportValueList` returned `, @(...)`, so the pipeline got the
    whole list as one item; it now emits the items.
  - `PSBoundParameters` has `ContainsKey`, not `Contains`.
- Test pitfalls: a command mocked twice (by `Register-PnPMock` and again
  in the test) gets no bound parameters in the second mock, so the
  round-trip test has its own read mocks; a `ListPipeBind` has no public ID
  (the test reads its private `_id`); `ConvertFrom-Json` turns ISO strings
  into DateTime, so the tests read JSON with System.Text.Json, as the
  importer does.
- Docs: new `docs/export.md`, README section "Export a list" (with a
  Contents entry and reference link), links from `conversion.md` and
  `resolvers.md`, AGENTS.md structure, `tests/Integration/README.md`.

### Checks run

- `tests/Unit/Export`: 46 tests pass (37 export, 9 round trip: CSV, XLSX
  and JSON re-imported as a dry run with every value equal to the item's
  value, write cmdlets mocked to throw).
- `openspec validate add-list-export --strict`: valid.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed, 1158 unit tests.

### Open / deferred

- Run `tests/Integration/ListExport.Tests.ps1` on the tenant, then archive
  `add-list-export`. The ShareGate import change still waits for a sample
  file.


---

## 2026-12-15 (part 49): list export proposed

### Done

- The user asked for the opposite direction: exporting list data
  (`/openspec-propose`). Decisions asked and answered:
  - purpose: **round trip**. The file uses the importer's value forms
    (people as e-mail, lookups as the shown value, terms as full path, ISO
    dates in the site time zone), so export → edit → import loses nothing;
  - formats: CSV, XLSX, JSON (XML later);
  - selection: default writable fields and all items; `-Fields` and `-View`;
    no free CAML.
- Proposed `add-list-export` on `spec/propose-list-export` (new capability
  `list-export`), branched from `main` while PR #56 was still open. Key
  design points:
  - D1: separate command `Export-SPListData` with its own short pipeline.
  - D2: a permission purpose for `Get-ImportTargetSchema` (view only).
  - D4: display-name headers with an internal-name fallback when ambiguous.
  - D6: a formatter registry, the inverse of the converter registry.
  - D8: an offset only for an ambiguous local time.
  - D9: rich text flattened with a warning.
  - D10: write through a temp file and move (no partial file).
  - Rejected: `-Direction Export` on the import cmdlet; writing rich-text
    HTML (the importer encodes it, so the markup would show literally).

### Checks run

- `openspec validate add-list-export --strict`: valid.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.

### Open / deferred

- Rebased onto `main` after PR #56 was merged. Next: apply
  `add-list-export`; a ShareGate import change waits for a sample file.


---

## 2026-12-15 (part 48): import result details implemented

### Done

- PR #55 (SharePoint export values) merged by the user. Nothing
  archivable (all open changes wait for tenant tests or for changes that
  do).
- Applied `add-import-result-details` on `feat/import-result-details`, all
  5 tasks:
  - `-IncludeDetails` switch with help and an `Out-GridView` example;
    option path `run.includeDetails` (command line only, D6).
  - `Get-ImportResultDetail` (ImportEngine.ps1) adds `Mapping`,
    `MappingIssues`, `TargetFields` and `Records` to `New-ImportResult` only
    when the switch is set (D1-D4). Row properties are read with
    `Get-ObjectPropertyValue` (StrictMode). Records are the run output's
    records, so dry run and real import share one shape.
  - Tests: `tests/Unit/Core/ResultDetails.Tests.ps1` (7, full
    `Import-SPListData` runs with mocked PnP: absent without the switch,
    mapping incl. unmapped/unfed, writable-only target fields, invalid
    record, planned upsert update with item 57 and changed field, real
    import item IDs, report without values) and the invalid profile
    fixture `include-details.json`.
  - Docs: `docs/import-execution.md` section "Details (`-IncludeDetails`)"
    with the privacy and memory notes; README example.

### Checks run

- Pester: 1097 passed, 0 failed (8 new).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.

### Open / deferred

- Archive after `add-upsert`. Next: `add-gui` (needs the user's Windows
  machine for the spike 1.1 and the manual checklist 5.2).

---

## 2026-12-14 (part 47): SharePoint export values implemented

### Done

- PR #54 (proposal) merged by the user. Nothing archivable (the change
  waits for `add-field-resolvers`).
- Applied `add-sharepoint-export-values` on `feat/sharepoint-export-values`,
  all 8 tasks:
  - Option wired like `resolveUserDisplayNames`: profile schema, option
    path and default, `-SharePointExportValues` switch with help,
    `New-ImportConversionSetting -SharePointExportValues`, conversion stage,
    report option allowlist. Fixtures: valid `full.json`, invalid
    `sharepoint-export-values-text.json`.
  - `ConvertFrom-ImportExportNotation` (ValueConversion.ps1) returns the
    list of labels for Lookup/LookupMulti `Label;#ID` strings and the value
    unchanged otherwise (returns with `, $Value` so lists survive the
    pipeline). Called after the PSObject unwrap in `ConvertTo-ImportFieldValue`
    and `Initialize-ImportResolution`.
  - `Get-ImportValueItem` uses `;#` as delimiter when the option is on and
    the string contains it.
  - `ConvertTo-TextFieldValue` trims Text strings and warns `text-trimmed`;
    non-string values (typed cells) are untouched; Note unchanged.
  - The flag is read through `Test-ImportSharePointExportValue`
    (`Get-ObjectPropertyValue`), because the module runs under
    `Set-StrictMode -Version 3.0` and tests build settings objects without it.
  - Docs: conversion.md, resolvers.md (new section "SharePoint export
    notation (opt-in)"), profiles.md option row, README (first-import hint,
    two troubleshooting rows).

### Checks run

- Unit tests: 1089 passed, 0 failed (25 new).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.

### Open / deferred

- Archive after `add-field-resolvers`. Suggest the user reruns the dry run
  with `-ResolveUserDisplayNames -SharePointExportValues`. Data questions
  remain (`global` term, choices `Excel` / `tbd`, PR cycle `6`).

---

## 2026-12-14 (part 46): SharePoint export values proposed

### Done

- PR #53 (display-name resolution) merged by the user. Nothing could be
  archived: the open changes wait for tenant integration tests or for
  `add-field-resolvers`.
- Proposed `add-sharepoint-export-values` on
  `spec/propose-sharepoint-export-values` (user decision from part 44: own
  change, own option `sharePointExportValues`):
  - D2: one preprocessing function, called both in `ConvertTo-ImportFieldValue`
    and in `Initialize-ImportResolution`, turns `Label;#ID` pairs of lookup
    values into a list of labels, so the existing shared rules give a
    single lookup one item, or `multiple-values-not-allowed`. Rejected:
    parsing in the lookup resolver (it only sees items after the `;` split,
    and the cache keys would differ between the two paths).
  - D3: `;#` replaces the delimiter when the string contains it.
  - D4: `String.Trim()` of Text values with the warning `text-trimmed`; the
    line break check runs on the trimmed text.
  - Deltas: `value-conversion` (MODIFIED "Text and Note values" and
    "Multi-value input", ADDED "SharePoint export lookup notation" and
    "Edge whitespace in single-line text"), `import-profiles` (ADDED option).

### Checks run

- `openspec validate add-sharepoint-export-values --strict`: valid.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.

### Open / deferred

- Apply it next (no tenant needed). Data questions for the user remain
  (`global` term, choices `Excel` / `tbd`, PR cycle `6`).

---

## 2026-12-14 (part 45): display-name resolution implemented

### Done

- PR #52 merged by the user; the branch was rebased onto it.
- Applied `add-user-display-name-resolution` on `feat/user-display-names`
  (all tasks except 4.1):
  - Option: schema, option path and default, `-ResolveUserDisplayNames`
    switch, resolver setting. A bound `:$false` overrides the profile.
  - Resolver (`UserResolver.ps1`): `SiteUsersByTitle` index in the
    `Get-PnPUser` pass, persons only (`i:0#.f|membership|`);
    `Invoke-ImportPeoplePicker -DisplayName` (PrincipalType 1, exact
    `DisplayText`, also for a resolved entity, because the picker resolves
    prefixes); the display-name branch after the group check, union by
    account, then the existing selection-group check and pending-user path.
  - `New-ImportResolution -MatchedBy`; only successful display-name
    resolutions carry the marker. `ConvertTo-ImportResolvedFieldValue`
    returns the cache keys of marked items as `DisplayNameMatches`; the
    conversion stage counts items and distinct keys into
    `$Context.DisplayNameMatches`; the report model gets the optional
    section `displayNameMatches { values, distinctNames }` (report schema)
    and the note. `resolveUserDisplayNames` is in the report's option list.
  - Integration test: resolves `SPLISTIMPORT_IT_USER` by its picker display
    text, expects the same user, and checks `DisplayText` = site user
    `Title` (design risk). Not run (needs the tenant).
  - Docs: resolvers (display names section, delimiter warning), profiles,
    reports, README, integration README.
- The user's machine: `Import-Module .\src\SPListImport.psd1` failed with
  "The required module 'PnP.PowerShell' is not loaded" although
  PnP.PowerShell was imported: 3.1.0 is installed, the manifest pins 3.5.0.
  Advice given: `Install-Module PnP.PowerShell -RequiredVersion 3.5.0
  -Scope CurrentUser -Force` (and ImportExcel 7.8.10), new session, import
  the manifest. Added a README troubleshooting row.

### Checks run

- Unit suite: 1064 passed, 0 failed (27 new tests).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1064 passed, 0 failed.

### Open / deferred

- Task 4.1 runs on the tenant before archiving.
- Next: propose `add-sharepoint-export-values`; data questions for the
  user (`global` term, choice `Excel` / `tbd`, PR cycle `6`).

---

## 2026-12-14 (part 44): loading without the manifest

### Done

- PR #51 (display-name proposal) merged by the user.
- The user's `.xlsx` rerun showed the real cause, with `-Verbose`: "Unable
  to find type [OfficeOpenXml.ExcelPackage]". The user had run
  `import-module .\src\SPListImport.psm1` (and imported PnP.PowerShell
  by hand first), so ImportExcel was never loaded. The XLSX diagnosis from
  part 42 called this a damaged package. That was wrong, and it is fixed.
- On `fix/load-without-manifest`: `src/Core/ModuleDependencies.ps1`
  (`Assert-ImportModuleDependency`, called at the end of the `.psm1`) and
  a type check in `Open-XlsxWorksheet`. Checked that `Get-Module` inside a
  module scope sees globally loaded modules.
- The user asked what to do about the dates: once the `.xlsx` loads, date
  cells are typed, so no culture is needed. The CSV path stays
  `-Culture de-DE`.

### Checks run

- `tests/Unit/ModuleDependencies.Tests.ps1`: 6 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1037 passed, 0 failed.

### Open / deferred

- The user reruns the `.xlsx` with the manifest import; then the remaining
  invalid values (persons pending `add-user-display-name-resolution`).

---

## 2026-12-14 (part 43): display-name resolution proposed

### Done

- PR #50 (XLSX diagnostics) merged by the user.
- The user asked for a change that resolves person display names. Asked
  two scoping questions; answers: opt-in (recommended), site users and
  directory (recommended).
- Created `add-user-display-name-resolution` on
  `spec/propose-user-display-names`:
  - proposal; design D1-D6; tasks (9);
  - delta `field-resolvers`: MODIFIED "User identifiers"; ADDED "User
    display names on request", "Display name ambiguity", "Display name
    matches noted in the report";
  - delta `import-profiles`: ADDED "User display name option".
- Own scope calls:
  - always ask the directory, even after a unique site match (D3);
  - exact `DisplayText` match only, for the resolved entity too, because
    the picker resolves prefixes;
  - a site user missing from the directory still resolves;
  - a marker on cached resolutions so the conversion stage counts items (D5);
  - a hint in `user-identifier-invalid` when the option is off.
- Checked: a bound switch overrides the profile, `:$false` included
  (`src/Core/Options.ps1`). FR-05 is the req-de reference.

### Checks run

- `npx openspec validate add-user-display-name-resolution --strict`: valid
  (INFO: the main spec `field-resolvers` does not exist yet; archive waits
  for `add-field-resolvers`).

### Open / deferred

- Apply after the merge. Task 4.1 needs the tenant, and also confirms
  whether the picker's `DisplayText` equals the user's `Title`.

---

## 2026-12-14 (part 42): dry-run analysis and XLSX diagnostics

### Done

- PR #49 merged. The user's rerun confirmed the CSOM term loading ("16
  term(s) read at depth 1"). The dry run completed: 1355 records, 1341
  invalid, 14 valid.
- Analysed the user's report files (issues, records, report.json; no values
  in them, `includeValuesInReport` false). Analysed in the session only:
  nothing from these files goes into the repository. Results by fix, in
  order: persons → 1221 still invalid; + dates → 560; + lookup → 474; +
  line breaks → 262; + terms → 116; + choices → 0.
- The user asked whether dates from a SharePoint Excel export can be
  handled. Answer: yes, with existing options. XLSX date cells are read as
  dates. For a CSV, `-Culture de-DE` accepts `04.12.2026` and
  `04.12.2026 13:45` (checked with `TryParseExact`); single-digit days or
  seconds need `-DateFormats`, which then replaces the culture patterns.
- The user's two `.xlsx` files failed with no reason given. On
  `fix/xlsx-unreadable-diagnostics`: `Get-XlsxUnreadableReason` checks the
  first bytes (up to 64 MB for the OLE directory search) and the error
  names the reason. Most likely cause in a corporate tenant: sensitivity
  label or rights management encryption. Not yet confirmed.

### Checks run

- `tests/Unit/Sources/XlsxSource.Tests.ps1`: 27 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1030 passed, 0 failed.

### Open / deferred

- The user reruns the `.xlsx` with the new code; the message names the reason.
- Decision pending: resolve person display names (a change) or fix the source.

---

## 2026-12-14 (part 41): terms read level by level

### Done

- PR #47 and #48 merged by the user (#48 rebased after #47; conflicts only
  in the session docs, both entries kept).
- The user's first rerun still showed the old message: the module was not
  reloaded (same window, "Reusing the connection ... from an earlier
  import"). The `-Verbose` output still confirmed the suspected step
  (`Get-PnPTermGroup -Includes TermSets`).
- Second rerun with PR #48: direct lookup by ID worked (group found);
  `Get-PnPTerm -IncludeChildTerms -IncludeDeprecated` failed with the same
  server-side "index" error.
- The user asked whether the app lacks permissions. Answer: very likely
  not. The term store, the term set and its group were readable. A
  permission problem raises access denied, not an index error, and with
  interactive sign-in the user's own rights apply.
- On `fix/term-tree-loading`: `Read-ImportTermSetTree` (CSOM, level by
  level, labels loaded per level, chunks of 200 via `Invoke-ImportTermLoad`,
  no term group, deprecated terms included as part of the hierarchy) is now
  step 1 in `Get-ImportTermSetTerm`. Steps 2-3 (group lookup, group search,
  `Get-PnPTerm`) are the fallback. New unit tests drive the reader with fake
  CSOM objects (context, store, set, terms). They found a real bug: the
  pipeline unrolled the client collections.
- Docs: `docs/resolvers.md` lookup order and error example.

### Checks run

- `tests/Unit/Converters/FieldResolvers.Tests.ps1`: 88 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1025 passed, 0 failed.

### Open / deferred

- The user reruns with `-Verbose` (new window, module reloaded) to confirm.

---

## 2026-12-14 (part 40): term set lookup diagnostics

### Done

- The user ran the tool on Windows against their tenant for the first time
  (screenshot). Expected behavior seen: the encoding hint, the
  `ClientIdRequired` hint, warnings for read-only targets. An `.xlsx` that
  "cannot be read as an XLSX workbook" was probably open in Excel or not
  really XLSX (not investigated).
- Bug: the dry run stopped with `TermSetUnavailable` ("Specified argument was
  out of the range of valid values. Parameter name: index"). The message
  format is .NET Framework, so it comes from the server. Suspected cause: the
  lookup enumerated all term groups with their term sets in one call.
- I first sent the user manual diagnostic commands. The user asked to build
  the diagnosis into the code instead. On `fix/term-set-lookup`:
  - `Get-ImportTermSetGroupId`: direct CSOM lookup by term set ID (default
    site collection term store when the field names none);
  - `Find-ImportTermSetGroupId`: fallback, one `Get-PnPTermSet -TermGroup`
    per group, unreadable groups skipped and noted;
  - `Get-ImportTermSetTerm`: the error names the IDs and every failed step;
    `ReadError` when something threw, `ObjectNotFound` when the term set is
    simply missing; `Get-PnPTerm` failures are now caught and named too;
    `-Verbose` logs each step with `Exception.ToString()`.
  - Checked against PnP.PowerShell 3.5.0: `Get-PnPTermSet` needs only
    `-TermGroup` and lists all term sets without `-Identity`;
    `Get-PnPTaxonomySession` takes `-Connection`.
- Docs: `docs/resolvers.md` (lookup order, error example), README
  troubleshooting row.
- User question answered: after `git pull`, reload the module
  (`Import-Module ...\SPListImport.psd1 -Force`, or a new pwsh window).
- Part 39 (GUI proposals, PR #47) was merged while this branch was open;
  the session docs conflicted and were resolved by a rebase (both entries
  kept, newest first).

### Checks run

- `tests/Unit/Converters/FieldResolvers.Tests.ps1`: 85 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1022 passed, 0 failed.

### Open / deferred

- The user reruns the dry run with `-Verbose` and the new code to confirm
  which step fails on their tenant. Not verified against a real tenant yet.

---

## 2026-12-14 (part 39): result details and GUI proposed

### Done

- PR #46 (add-edit-permission-check) merged by the user. Nothing to
  archive (all waits for the tenant).
- The user chose "GUI (phase 4)". Explore session (no code). User answers:
  - audience: admins who already use PowerShell, and power users;
  - platform: Windows only is fine;
  - size: a few thousand rows, recurring imports → approach 1.
- Findings that shaped the proposals:
  - same-process GUI: no JSON process contract, previews with values are
    in memory only, the PnP connection is shared;
  - the engine is one pass; a GUI with loops needs either a full dry run
    per change (approach 1) or a staged engine API (approach 2, rejected
    for now);
  - `Import-SPListData` already returns `SPListImport.ImportResult`, but
    only with counts and paths. `RunOutput` (`src/Reporting/RunOutput.ps1`)
    already holds records with values and issues, and the mapping stage
    holds all rows including unmapped ones.
  - The GUI is listed in req-de.md "Phase 4: Optionales GUI", not §8 as
    TODO.md said (corrected).
- Created on `spec/propose-gui`:
  - `add-import-result-details`: proposal, design D1-D6, tasks (4), delta
    `import-command` with 3 ADDED requirements (detailed result on request,
    records in it, not persisted). "Result object" is not MODIFIED because
    `add-upsert` already modifies it.
  - `add-gui`: proposal, design D1-D7, tasks (7 groups), new capability
    `gui` (13 requirements). Key decisions: separate module
    `gui/SPListImport.Gui/`; logic without WPF types, tested on Linux; one
    long-lived worker runspace (spike first, with a fallback); a check
    fingerprint gates Import; the GUI's own confirmation dialog, then
    `-Confirm:$false`; Import runs the saved profile; the saved profile
    freezes the full mapping; Windows CI job loads the XAML; manual
    checklist for the full flow.

### Checks run

- `npx openspec validate add-import-result-details --strict` and
  `npx openspec validate add-gui --strict`: valid.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1015 passed, 0 failed.

### Open / deferred

- Apply `add-import-result-details` after the merge.
- `add-gui` needs the user's Windows machine for the spike (task 1.1) and
  the manual checklist (task 5.2).
- Open question in the `add-gui` design: site and list pickers instead of
  text fields.

---

## 2026-12-13 (part 38): edit permission check implemented

### Done

- PR #45 (proposal) merged by the user. Nothing archived (waits for
  `add-sharepoint-connection-and-schema-discovery` and `add-upsert`).
- Applied `add-edit-permission-check` on `feat/edit-permission-check`,
  5/5 tasks:
  - `src/SharePoint/Connection.ps1`: `Test-ImportListPermission -List
    -Permission AddListItems|EditListItems` replaces
    `Test-ImportAddPermission`.
  - `src/SharePoint/SchemaDiscovery.ps1`: add check only for
    `insert`/`upsert`; edit check for `update`/`upsert` with
    `SPListImport.EditPermissionMissing` (real import) or a warning (dry
    run); add is checked first. `CanEditItems` on the target schema.
  - Tests: 7 new in `tests/Unit/SharePoint/Connection.Tests.ps1` (upsert
    dry run warns; real update/upsert stops before `Get-PnPField`,
    `Get-PnPListItem`, `Add-PnPListItem`, `Set-PnPListItem`; update without
    add runs; insert without edit silent; upsert without both reports add
    first; dry run warns twice).
  - `tests/Unit/TestHelpers/PnPMocks.psm1`: `Register-PnPMock -Permission`
    and `New-PnPMockPermission -Kind` default to View, Add and Edit (the
    Contribute level). Without that, 4 safety tests of update/upsert runs
    failed with the new error, which was the intended behavior.
  - Docs: `docs/sharepoint-connection.md` (table write mode → permissions,
    error ID), `docs/import-execution.md`, README troubleshooting.

### Checks run

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1015
  passed, 0 failed (was 1008).

### Open / deferred

- Archive after `add-sharepoint-connection-and-schema-discovery` and
  `add-upsert` (tenant).

---

## 2026-12-13 (part 37): edit permission check proposed

### Done

- PR #44 (add-upsert) merged by the user. Nothing to archive: every open
  change waits for the tenant, directly or through a change it modifies.
- Asked the user what comes next (options: edit permission check, tenant
  step, new source, GUI). The user chose the edit permission check.
- Created `add-edit-permission-check` on
  `spec/propose-edit-permission-check`:
  - proposal, design D1-D4, tasks (5);
  - delta `sharepoint-connection`: MODIFIED "Add permission checked before
    writing" (only `insert`/`upsert`; new scenario: `update` without add
    permission runs), ADDED "Edit permission checked before writing"
    (`update`/`upsert`; dry run warns, real import stops with
    `SPListImport.EditPermissionMissing` before reading fields or items).
- Found while scoping: an `update` run by an identity that may edit but
  not add items is stopped today by `AddPermissionMissing`; the change
  fixes that.
- Own scope calls (design): the check stays at the schema stage; `upsert`
  always needs both permissions (rejected: skip the add check when
  validation plans no create, because the outcome would depend on the
  data); with both missing, `AddPermissionMissing` is reported first; no
  integration test (needs a second, restricted identity).
- Corrected the historical reference: the permission check comes from
  req-de.md FR-02, not §7.

### Checks run

- `npx openspec validate add-edit-permission-check --strict`: valid (INFO:
  the main spec `sharepoint-connection` does not exist yet, so archive
  waits for `add-sharepoint-connection-and-schema-discovery`).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1008 passed, 0 failed.

### Open / deferred

- Apply `add-edit-permission-check` after the merge.

---

## 2026-12-13 (part 36): upsert implemented

### Done

- PR #43 (proposal) merged by the user. Nothing archived: `add-upsert`
  modifies five changes that wait for the tenant.
- Applied `add-upsert` on `feat/add-upsert`, 17/17 tasks (task 5.1: the
  integration test is written but not run, needs the tenant):
  - Profile schema: `options.writeMode` (enum) and `options.keyFields`
    (`minItems` 1, `uniqueItems`), with messages for both keywords; three
    invalid fixtures; `profiles/example-upsert.json`.
  - `-WriteMode` (ValidateSet) and `-KeyFields`; the parameter overrides
    the profile.
  - New `src/Core/WriteMode.ps1`: `Assert-ImportWriteMode` (before
    connecting; `WriteModeInvalid`, `KeyFieldsMissing`, warning for key
    fields in `insert`), `Assert-ImportKeyField` (`KeyFieldInvalid`,
    `KeyFieldNotIndexed` above the 5,000 threshold),
    `Set-ImportRecordMatch` (one query on the first key field, composite
    key compared like unique values; `key-value-missing`,
    `key-duplicate-in-source`, `key-ambiguous`, `key-not-found`),
    `Set-ImportRecordChange` (type-aware comparison; URL, taxonomy and
    pending users count as changed; no change → `Unchanged`).
  - Validation: update records skip the required-value checks; the unique
    check against the list ignores the record's own item; an unmapped
    required field stops only an executing `insert` run.
  - Write stage: `Set-PnPListItem -Identity -Values <changed fields>
    -UpdateType Update` in the same batch as creates; 2xx → `Updated`.
  - Reports: `reportVersion` 2 (`action`, `changedFields`, counts
    `updated`/`unchanged`, `resume.skippedUpdated`), `ChangedFields` in
    `records.csv`, new `src/Reporting/UpdatesFile.ps1`
    (`<runId>.updates.csv`: RunId, Locator, ItemId, Field, OldValue,
    NewValue).
  - Resume: accepts versions 1 and 2; a version 1 report means `insert`;
    a different write mode or key fields → `ResumeOptionNotAllowed`;
    `Updated`/`Unchanged` are never processed again.
  - Prompt and dry-run summary show create/update/unchanged counts.
  - Safety architecture test allows `Set-PnPListItem` only in
    `WriteStage.ps1`.
  - Docs: safety convention reworded (AGENTS.md, config.yaml,
    CONTRIBUTING, README, docs/safety.md); write modes documented in
    profiles, import-execution (new section "Updating existing items"),
    validation, reports (updates file), resume, sharepoint-connection and
    the README (common task, statuses, troubleshooting, limitations).
- Deviation from the proposal: the updates file is `<runId>.updates.csv`
  instead of `<runId>-updates.csv`, because report retention only
  recognizes `<runId>.<kind>`. design.md and tasks.md updated.
- Own scope call: the *Edit Items* permission is not checked in advance
  (schema discovery checks only *Add Items*). SharePoint rejects the update
  and the record is `Failed`; documented. Not raised with the user yet.

### PowerShell pitfalls found

- A function returning `, [string[]]` must be assigned before `foreach`.
- `$x = if (...) { ... } else { @() }` gives `$null`; use `@(if ...)`.
- `ListItemPipeBind.ToString()` is not the ID; mocks use `$Identity.Id`.
- `-WarningVariable` does not capture a warning in a `Should -Throw`
  block; call the function with `3>&1`.

### Checks run

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 1008
  passed, 0 failed (was 962). PSScriptAnalyzer on
  `tests/Integration/ItemUpdate.Tests.ps1`: clean. Without the
  environment variables it skips its 6 tests.

### Open / deferred

- Run `ItemUpdate.Tests.ps1` against the tenant, then archive `add-upsert`
  after the five changes it modifies.
- Possibly check *Edit Items* before an update run (user decision).

---

## 2026-12-13 (part 35): upsert proposed (interactive)

### Done

- PR #42 merged by the user; `main` updated, branch deleted. Nothing to
  archive (the setup script had no change).
- User question (German): does the import write in batches or line by
  line? Answer: both, through `options.batchSize` (1-1000, default 100;
  PnP batch per chunk, `batchSize` 1 = item by item). No change.
- User asked to propose upsert interactively. Decisions (AskUserQuestion):
  - Write modes `insert` (default) / `update` / `upsert` as option
    `writeMode`; also `-WriteMode` on the command line, which overrides the
    profile.
  - Matching by a new `keyFields` option (composite key), separate from
    `duplicateCheckFields`. Rejected: reusing `duplicateCheckFields`;
    matching by item ID.
  - Empty source cell on update: leave the field unchanged. Rejected:
    clear; configurable.
  - Key matches several items, or two source rows share a key: validation
    error. Rejected: update all matches.
  - Guard: the user rejected an extra `-AllowUpdate` switch: "the tool is
    new, no productive installation known, let's reconsider the
    convention". Follow-up decision: "Profile decides, prompt shows":
    replace "Insert only" with "writes limited to the write mode"; no
    delete, no schema change; the confirmation and the dry run show the
    create and update counts.
  - Traceability: changed fields plus old and new values (updates file).
    Rejected: field names only; ID only.
  - Matched item with identical values: status `Unchanged`, not written.
- Created `add-upsert` on `spec/propose-upsert`:
  - proposal;
  - new capability `item-update` (8 requirements);
  - deltas: `import-safety` (RENAMED + MODIFIED "Insert only" → "Writes
    limited to the write mode"; confirmation; snapshot test),
    `import-execution`, `dry-run`, `record-validation`, `import-reporting`
    (counts, record entries, value exception, updates file),
    `import-resume`, `import-command` (`-WriteMode`, `-KeyFields`, result
    counts), `import-profiles` (options);
  - design D1-D8; tasks (17).
- Own scope calls recorded in the proposal and design:
  - key types limited to Text, Number, Integer and single-value Choice;
  - text keys case-insensitive (as CAML compares them);
  - `Set-PnPListItem -UpdateType Update` in the same batch as creates
    (`-Batch` checked locally in PnP 3.5.0);
  - `reportVersion` 2;
  - last writer wins, documented;
  - `Unknown` updates keep the `-IncludeUnknown` rule;
  - `-KeyFields` parameter, because every option has one.
- Six deltas modify capabilities that are still deltas of unarchived
  changes, so `openspec validate` notes that archive would refuse them
  until those changes are archived. Archive order recorded in tasks and
  TODO.

### Checks

- `npx openspec validate add-upsert --strict`: valid.
- `npx openspec validate --all`: 19/19 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 950, OpenSpec 19/19; no code changed).

### Next

- After the merge: apply `add-upsert` (no tenant needed except the
  integration test 5.1). Archive it after the five changes it depends on.

## 2026-12-13 (part 34): integration test list setup script

### Done

- PR #41 merged by the user. `add-national-cloud-support` stays active
  (waits for `add-sharepoint-connection-and-schema-discovery`).
- Every open item needs the tenant or a user scope decision, so this
  session lowered the cost of the tenant step: new
  `tests/Integration/Initialize-TestList.ps1` (test tooling, no OpenSpec
  change: not pipeline behavior). It builds the lookup target list, the
  test list with the 17 README fields and an `ItCode` seed item; adds only
  what is missing; `-WhatIf` supported. README section "Setting up the test
  lists".
- PnP details: `-List` is a `ListPipeBind` (only `ListInstance` is public;
  `ToString()` returns the name or ID), so the script passes list titles
  and the mocks read `"$List"`. `-Connection` needs a real `PnPConnection`
  (`New-PnPMockConnection`). In mock bodies, `$script:` resolves to the
  invoked script's scope, so the mocks use unqualified variables that
  resolve up to the test file.
- Lint (the checks lint only `src` and `build`): renamed helpers to avoid
  state-changing verbs; `PSShouldProcess` suppressed on `Get-OrNewList`,
  which uses the script's `$PSCmdlet`.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 950 from
  943). PSScriptAnalyzer on the two new files: clean.

### Next

- The script has not run against a tenant. With a test site: run it with
  `-WhatIf`, then for real, then the integration tests (TODO P1).

## 2026-12-13 (part 33): national clouds implemented

### Done

- PR #40 (proposal) merged by the user. Nothing to archive first.
- Applied `add-national-cloud-support` on `feat/add-national-cloud-support`:
  4/4 tasks.
  - `src/SharePoint/Clouds.psd1` (D1): `sharepoint.com` → Production,
    `sharepoint.us` → USGovernmentHigh, `sharepoint-mil.us` →
    USGovernmentDoD, `sharepoint.cn` → China, each with a display name.
  - `Get-SharePointCloud` (https, host `^[a-z0-9-]+\.<escaped suffix>$`);
    `Test-SharePointOnlineUrl` is now `$null -ne (Get-SharePointCloud ...)`.
    The `SiteNotSupported` message lists the host forms from the table and
    still contains "Only SharePoint Online".
  - `Connect-ImportTarget` adds `AzureEnvironment` only when it is not
    Production (D3); the verbose line reads "(Interactive, US Government
    GCC High, client ID ...)". Passed/current/cached connections unchanged
    (D4).
- Tests (+24) in `Connection.Tests.ps1`. The `New-TestContext` helper used
  `@{...} + $Bound`, which throws on a duplicate `SiteUrl`; it now copies
  `$Bound` over the defaults. Pitfall: `$bound` and `$Bound` are the same
  variable in PowerShell (case-insensitive), so the copy target is
  `$parameters`.
- The docs test rejects any `` `-Name` `` span that is not an
  `Import-SPListData` parameter, so `-AzureEnvironment` appears only inside
  a `Connect-PnPOnline ...` code span.
- Docs: `docs/sharepoint-connection.md` (new "National clouds" section,
  "not yet verified" note with `-Connection` as the escape hatch, error
  table), README (requirements + Changed note, error table).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 943 from 919,
  OpenSpec 18/18, PSScriptAnalyzer clean).

### Next

- After the merge: do **not** archive `add-national-cloud-support`; it
  waits for `add-sharepoint-connection-and-schema-discovery` (tenant).
  Remaining "Later" items (GUI, REST/SQL sources, upsert) need user scope
  decisions; otherwise the tenant work in TODO P1.

## 2026-12-13 (part 32): national clouds proposed

### Done

- PR #39 merged by the user. `add-report-retention` stays active (waits for
  `add-import-reporting`).
- User asked to propose national clouds (the smallest "Later" item).
  Created `add-national-cloud-support` on `spec/propose-national-clouds`:
  proposal, delta spec (`sharepoint-connection`: MODIFIED "SharePoint
  Online only", ADDED "Sign-in to the site's cloud"), design D1-D4, tasks
  (4).
- Research: PnP.PowerShell 3.5.0 `-AzureEnvironment` values are
  Production, PPE, China, Germany, USGovernment, USGovernmentHigh,
  USGovernmentDoD, BleuCloud, DelosCloud, GovSGCloud, Custom (help XML).
  PnP.Framework.dll contains `login.microsoftonline.us`,
  `login.chinacloudapi.cn`, `graph.microsoft.us`, `dod-graph.microsoft.us`,
  `microsoftgraph.chinacloudapi.cn`, `login.sovcloud-identity.{de,fr,sg}`.
  Host mapping: `sharepoint.us` → USGovernmentHigh, `sharepoint-mil.us` →
  USGovernmentDoD, `sharepoint.cn` → China; GCC moderate stays on
  `sharepoint.com`/Production.
- The modified requirement lives in the unarchived
  `add-sharepoint-connection-and-schema-discovery`, so
  `openspec validate` notes that archive would refuse the delta until that
  change is archived. Recorded in proposal and tasks.

### Checks

- `npx openspec validate add-national-cloud-support --strict`: valid.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (OpenSpec 18/18; no code changed).

### Next

- After the merge: apply `add-national-cloud-support` (no tenant needed);
  archive it only after `add-sharepoint-connection-and-schema-discovery`.

## 2026-12-12 (part 31): connection settings archived, report retention implemented

### Done

- PR #38 merged by the user. On `feat/add-report-retention`, first commit:
  archived `add-profile-connection-settings` (`import-profiles` +5, ~3,
  1 renamed; `mapping-assistance` ~1).
- Applied `add-report-retention`: 5/5 tasks.
  - Options and parameters as designed; `ValidateScript` instead of
    `ValidateRange` so the message says "at least 1" (same reason as the
    suggestion threshold). Both options are in the report's
    `options.options`.
  - `src/Reporting/ReportRetention.ps1`: discovery (D1; IDs whose date does
    not parse, such as month 13, are ignored), selection (D2-D4; exactly N
    days old is kept, `>` not `>=`), removal and summary (D5, D6).
  - Called from `Write-ImportReport` after the report paths, so it also
    runs for an aborted run whose report was written. `Write-ImportReport`
    got an optional `-Cmdlet`; the engine passes it.
  - Confirmation (D5): the cmdlet's `ShouldProcess` is used only when
    `-WhatIf` is on or `-Confirm` is explicitly bound. Otherwise removal
    proceeds without a prompt (the cmdlet's `ConfirmImpact = 'High'` would
    prompt on every run). Without a cmdlet (internal calls), `-WhatIf`
    writes an equivalent "What if:" information line.
  - PSScriptAnalyzer: the `PSShouldProcess` suppression must sit on the
    function that calls `ShouldProcess` (`Test-ImportReportRemoval`).
- Tests (+23): discovery, selection (each spec scenario plus boundary, ID
  tiebreak, current run with files, protected run counted toward N, no
  rule), engine runs (no rule, dry run order and summary, keep-N, profile
  and override, unrelated files and subdirectory, `-WhatIf`, locked file,
  real import with `-Confirm:$false`, 0 rejected before connecting, report
  options), resumed-run protection with the what-if listing; profile
  fixtures (full with both keys, invalid `reportRetentionRuns: 0`).
  Pester 6 has no fall-through for filtered mocks, so the locked-file test
  adds a default `Remove-Item` mock that calls the real cmdlet.
- Docs: `docs/reports.md` (new retention section), `docs/profiles.md`
  table, README (report files section, Changed note).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 919 from 896,
  OpenSpec 17/17, PSScriptAnalyzer clean after the suppression fix).

### Next

- After the merge: do **not** archive `add-report-retention` yet; it waits
  for `add-import-reporting`, which waits for the tenant integration tests.
  All four "Later" proposals are now implemented; the remaining work is the
  tenant-dependent integration tests and archives (TODO P1).

## 2026-12-12 (part 30): threshold archived, profile connection settings implemented

### Done

- PR #37 merged by the user. On `feat/add-profile-connection-settings`,
  first commit: archived `add-suggestion-threshold-option`
  (`import-profiles` +1, `mapping-assistance` +1).
- Applied `add-profile-connection-settings`: 8/8 tasks.
  - Schema: `schemaVersion` `enum [1, 2]`, `connection` object (D1, D5),
    top-level `if {schemaVersion: const 1} then {properties: {connection:
    false}}` so the gate error lands at `/connection`. JsonSchema.Net list
    output also reports the failing `if` branch ("Must be 1" at
    `/schemaVersion` for every version 2 profile); errors whose evaluation
    path starts with `/if` are now skipped. Added an `enum` message.
  - Rule layer: supported versions 1, 2; "Connection settings need
    schemaVersion 2" at `/connection`; one-sign-in-method check (only for
    version 2, so the version message wins); exact-pointer exemptions (D2).
    The secret message now reads "Secrets do not belong in a profile ..."
    and names `-CertificatePassword` and the version 2 `connection` object.
  - `Read-ImportProfile` resolves a relative `connection.certificatePath`
    like `source.path`.
  - Options (D3): `connection` joined `$script:ProfileSections`;
    `connection.connection` and `connection.certificatePassword` are never
    read from a profile. Decision beyond the design: `-DeviceLogin:$false`
    does not count as a command-line method (only truthy values clear the
    profile's method), so it cannot silently drop a profile certificate.
  - Save (D4): `Get-ImportProfileDocument` writes `connection` (client ID,
    tenant, the method chosen by `Get-ImportAuthenticationMethod`, the full
    certificate path) and version 2 only when something is set and no
    connection object was passed.
  - `ClientIdRequired` / `TenantRequired` messages mention the profile keys.
- New example `profiles/example-unattended.json` (validated by
  `Test-ImportProfiles`); the docs test now checks every
  `<!-- example: ... -->` block in `docs/profiles.md` against its file.
- Tests (+23): profile fixtures (2 valid, 5 invalid, unsupported version
  now 3), option precedence (profile values, per-key override, method
  replacement, `-DeviceLogin:$false`, `-Connection`), relative certificate
  path, mocked sign-in (profile thumbprint, device login override, passed
  connection, end-to-end certificate file from a profile file), save
  (version 1 without sign-in settings, version 2 with full certificate
  path and no password, version 1 with `-Connection`), safety row for
  `connection.certificatePassword`.
- Docs: `docs/profiles.md` (sign-in settings, no secrets, paths,
  versions), `docs/sharepoint-connection.md` (precedence table),
  `docs/mapping.md` (`-SaveProfile`), README (bullets, Changed note).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 896 from 873,
  OpenSpec 18/18, profiles valid/invalid as expected).

### Next

- After the merge: archive `add-profile-connection-settings`, then apply
  `add-report-retention` (archive it only after `add-import-reporting`).

## 2026-12-12 (part 29): txt archived, suggestion threshold implemented

### Done

- PR #36 merged by the user. On `feat/add-suggestion-threshold-option`,
  first commit: archived `add-txt-as-tsv-default` (main spec
  `tabular-sources` +1, ~1). Archive and implementation share one PR this
  time to save a merge round; they are separate commits.
- Applied `add-suggestion-threshold-option`: 4/4 tasks.
  - `options.suggestionThreshold` (default 75) in the options object,
    the profile schema and the report's effective options.
  - `-SuggestionThreshold` uses `ValidateScript` with a custom
    `ErrorMessage` instead of `ValidateRange`, because the spec requires the
    error to name the allowed range and `ValidateRange` names only the
    violated bound.
  - `Get-ImportMappingSuggestion -Threshold` compares
    `[int] [Math]::Round($score * 100)` with the threshold, the same rounding
    the warnings and the dialog display (D1).
- Tests (+9): fixed scores via a mocked `Get-ImportNameSimilarity` (76 %,
  65 %, 74.6 % shown as 75 %, 74.4 %) at thresholds 75/90/60, the range
  check, option precedence, profile fixtures (full with 85, invalid 101),
  and engine runs (threshold 100 suppresses the warning, report records 75
  and 100, 30 fails before connecting).
- Docs: `docs/mapping.md` § Suggestions, `docs/profiles.md` table, README
  (option and Changed note).

### Checks

- Unit tests: 873 passed (from 864).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 873, OpenSpec
  19/19).

### Next

- After the merge: archive `add-suggestion-threshold-option`, then apply
  `add-profile-connection-settings`.

## 2026-12-12 (part 28): add-txt-as-tsv-default implemented

### Done

- PR #35 (four proposals) merged by the user. Applied
  `add-txt-as-tsv-default` on `feat/add-txt-as-tsv-default`: 4/4 tasks.
- `.txt` added to the `tsv` registration (D1).
- Guard (D2): `Assert-TextFileTabDelimited` runs inside the delimiter
  callback of `Read-DelimitedFile`, so it checks the real header line (also
  with `-HeaderRow`) and fails in the source-info step, before connecting.
  It applies only when the extension is `.txt` and neither `source.format`
  nor `source.delimiter` is set; `-Format tsv` skips it.
- Fixtures: `unicode-text.txt` (UTF-16 LE with BOM, marked `-text` in
  `.gitattributes`), `comma.txt`, `single-column.txt`.
- Tests: CSV/TSV adapter (+8: UTF-16 `.txt`, single column, comma and
  semicolon guard, `-Delimiter`, `-Format csv`, `-Format tsv`, `.tsv` not
  guarded), registry (`.txt`/`.TXT`), and an engine-level test that the
  guard fails before any PnP call.
- Docs: `docs/sources/tabular.md` (table, new "`.txt` files" section,
  example without `-Format tsv`, error table), README (formats, Changed
  note).

### Checks

- Unit tests: 864 passed (from 853).
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 864, OpenSpec
  20/20).

### Next

- After the merge: archive `add-txt-as-tsv-default`, then apply
  `add-suggestion-threshold-option`.

## 2026-12-12 (part 27): four "Later" changes proposed

### Done

- PR #34 (archive of `add-nested-field-paths`) merged by the user.
- The user chose "All" for the four small "Later" items, so four changes
  were proposed (planning only) on `spec/propose-later-backlog`:
  - `add-profile-connection-settings`: profile `schemaVersion` 2 with a
    `connection` object (`clientId`, `tenant`, `certificateThumbprint`,
    `certificatePath`, `deviceLogin`). Secrets stay forbidden; only the two
    exact paths `/connection/certificateThumbprint` and
    `/connection/certificatePath` are exempt from the secret-key rule. The
    sign-in method is one setting for precedence. `-SaveProfile` writes
    version 2 only when it writes `connection`. Deltas: `import-profiles`
    (RENAMED "No secrets or authentication settings in profiles" → "No
    secrets in profiles", plus MODIFIED and ADDED), `mapping-assistance`
    (MODIFIED save requirement).
  - `add-suggestion-threshold-option`: `-SuggestionThreshold` /
    `options.suggestionThreshold`, integer percent 50-100, default 75,
    compared on the rounded score as displayed (D1; tiny boundary change
    noted). Deltas: ADDED only (`mapping-assistance`, `import-profiles`).
  - `add-report-retention`: new capability `report-retention`;
    `-ReportRetentionDays` and `-ReportRetentionRuns` (both allowed, either
    rule removes), also in profile `options`. Whole runs only, by run ID,
    directly in the report directory; current and resumed runs protected;
    `-WhatIf` lists; failures are warnings. Archive after
    `add-import-reporting`.
  - `add-txt-as-tsv-default`: `.txt` → `tsv`, with a guard that fails a
    `.txt` header line with comma/semicolon but no tab (unless `-Format` or
    `-Delimiter` is given).
- User decisions (AskUserQuestion): connection settings as "v2 + connection
  object"; retention as an import option (no separate cmdlet, so the
  single-entry-point rule stays); retention rules "both, either can be
  set". Decided without asking (recorded in the designs): threshold as an
  integer percent 50-100; retention runs in dry runs too; `.txt` guard
  instead of delimiter sniffing.
- No two changes MODIFY the same requirement, so they can be archived in
  any order (except retention after `add-import-reporting`).

### Checks

- `npx --no-install openspec validate --changes --strict`: 11/11 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 853 passed,
  OpenSpec 20/20).

### Next

- Apply the changes when the user asks, in the order listed in `TODO.md`.

## 2026-12-12 (part 26): add-nested-field-paths archived

### Done

- PR #33 (implementation) merged by the user. Archived
  `add-nested-field-paths` with `npx --no-install openspec archive --yes` on
  `chore/archive-add-nested-field-paths`; it moved to
  `openspec/changes/archive/2026-12-12-add-nested-field-paths/`.
- Main specs synced (totals + 9, ~ 3, - 2):
  - `json-source`: + "Nested objects become path fields", "Arrays of
    objects are not imported", "Skipped content where other records deliver
    a field"; ~ "Field set across records"; - "Nested content is not
    imported".
  - `xml-source`: + "Nested elements become path fields", "Repeated nested
    elements and mixed content are not imported", "Skipped content where
    other records deliver a field", "Attributes below the record";
    ~ "Fields from attributes", "Field set across records"; - "Nested
    content is not imported".
  - `source-adapters`: + "Field paths in hierarchical sources", "Field
    paths are unique like field names".
- No doc linked to the change's delta specs, so no link changes were
  needed (the user docs already point at the main specs).

### Checks

- `npx --no-install openspec validate --specs --strict`: 9/9 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 853 passed,
  OpenSpec 16/16).

### Next

- With the tenant: the integration tests and the archives waiting for them
  (TODO P1). Without it: ask the user which "Later" idea to propose next
  (TODO P2).

## 2026-12-11 (part 25): add-nested-field-paths implemented

### Done

- PR #32 (proposal) merged by the user. Applied `add-nested-field-paths`
  (`/openspec-apply-change`) on `feat/add-nested-field-paths`: 11/11 tasks.
- Shared helpers in `src/Sources/SourceRecord.ps1`:
  - `Test-SourcePathDelivered` (D5): skipped path `P` is "delivered" when the
    field set has `P` or a name starting with `P.` (ordinal, so
    `historyNote` and `History` do not count).
  - `Register-SourceFieldPath` (D4): records each field name with its
    *shape*, the comma-separated lengths of the names on its path
    (`owner.mail` from a path is `5,4`, a literal key is `10`). The same name
    with another shape throws `DuplicateFieldName` naming both ("the name
    'owner.mail' and the path 'owner' > 'mail'"). Rejected: a per-name
    "literal or path" flag, which misses `a.b > c` against `a > b.c`.
    Case-only differences still go through `Assert-UniqueSourceFieldName`.
- JSON (`JsonSource.ps1`): `Add-JsonObjectEntry` walks the record
  recursively; objects recurse, arrays with objects or arrays are skipped,
  `{}` gives nothing; duplicate keys are reported with their full path. The
  walk returns entries (`Name; Shape; Element`) instead of a name dictionary,
  so a collision inside one record is caught too.
- XML (`XmlSource.ps1`): `Add-XmlElementContent` walks the record; attributes
  first at every level (`Get-XmlFieldAttribute`, XSI and namespace
  declarations excluded), single elements with children recurse, repeated
  ones and mixed content (`Test-XmlMixedContent`) are skipped; attributes of
  repeated text-only elements become lists (D6).
  - Side fix: child-element groups now use an ordinal dictionary. Before,
    `<Tag>` and `<tag>` in one record were merged silently into one list by
    PowerShell's case-insensitive `[ordered]@{}`; now they reach
    `Assert-UniqueSourceFieldName` and stop the read like any case-only
    duplicate.
- Changed fixtures meaning: `nested.json` and `nested.xml` now deliver
  `owner.mail` and `owner` (no skip, no `read-value-nested`); only `history`
  and `note` are skipped. The end-to-end warning tests use `history` arrays
  and repeated `<phase>` elements instead of `owner` objects.
- New fixtures: `json/paths.json`, `json/skipped.json`,
  `json/path-collision.json`, `xml/paths.xml`, `xml/skipped.xml`,
  `xml/path-collision.xml`, `profiles/valid/path-mapping.json`.
- New test file `tests/Unit/Sources/FieldPaths.Tests.ps1` (tasks 4.1, 4.2):
  dry runs with `-IncludeValuesInReport -Verbose`; `owner.mail` from JSON
  and XML matches `OwnerMail` ("Owner Mail") by normalized name, manual
  `-Mapping @{ 'owner.mail' = 'Contact' }` and a profile with the same key
  work, and the converted values (locator stripped) are identical for both
  formats.
- `build/Measure-Import.ps1`: `-Format json` and `-Nested` (implies json;
  `Title` plus `plan: { Budget, Start, status: { name } }`, mapped with
  `-Mapping`).
- Docs: `docs/sources/json.md`, `docs/sources/xml.md` (path fields, still
  skipped, collisions, behavior change; the `jq` example now flattens an
  array of objects), `docs/mapping.md` (new "Field paths" section,
  `owner.mail` → `ownermail`), README (JSON and XML section, "Changed" note,
  limitations), `docs/reports.md` and `docs/architecture/source-adapters.md`
  (paths in `skippedNested`, anchors), report schema description.

### Benchmark (task 4.3)

`pwsh ./build/Measure-Import.ps1` in the Nix shell, 10,000 records, batch
size 100, fake PnP. Machine: pwsh 7.6.9, Ubuntu 26.04.1 LTS, Intel Core
Ultra 5 125U, 14 logical CPUs.

| Variant | Read-ImportSource | Total | Records/s |
|---|---|---|---|
| `-Format csv` (baseline check) | 7.28 s | 45.5 s | 220 |
| `-Format json` (flat) | 11.64 s | 57.1 s | 175 |
| `-Nested` (json) | 12.95 s | 58.7 s | 170 |

The CSV run matches the part-16 baseline (220 records/s). The nested walk
costs about 1.3 s per 10,000 records (about 0.13 ms per record) in the read
stage. No action needed.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed; Pester 853 passed (817
  before), PSScriptAnalyzer clean, profiles valid (incl. `path-mapping.json`),
  `openspec validate --all --strict` 17/17.

### Not done

- Not archived: waits for the user's review and merge (no tenant needed;
  archive afterwards with `/openspec-archive-change add-nested-field-paths`).

## 2026-12-11 (part 24): add-nested-field-paths proposed

### Done

- PR #31 merged by the user. Proposed `add-nested-field-paths`
  (`/openspec-propose`), all four artifacts, `openspec validate --strict`
  passes. Planning only: no code changed.
- User decisions (asked before writing):
  - **auto-flatten**: every nested value outside arrays of objects becomes a
    path field, so automatic matching works on it (rejected: opt-in per
    mapped path);
  - **dots for both formats**: `owner.mail`, XML attributes `owner.@id`
    (rejected: `owner/mail` for XML). `-RecordPath` keeps its released
    per-format syntax.
- Deltas: `source-adapters` ADDED "Field paths in hierarchical sources";
  `json-source` and `xml-source` REMOVED "Nested content is not imported",
  ADDED the flattening and the still-skipped cases, MODIFIED "Field set
  across records" (and `xml-source` "Fields from attributes": attributes of
  child elements become `amount.@currency`).
- Design: one recursive walk per adapter (D3), origin-aware collision check
  for literal dotted names (D4), `read-value-nested` generalized to "skipped
  where other records deliver a field" (D5), attribute lists for repeated
  elements (D6).
- Finding: the shell's `openspec` on PATH was a stale global install
  (1.13.1, `~/.local/bin`), not the pinned 2.3.0. It lacks
  `instructions create` and is more lenient: CI (`npx`, 2.3.0) failed the
  first push of this PR on three "requirement text is very long (>500
  characters)" warnings, which `--strict` turns into errors. The three
  requirements were split. Use `npx openspec` (or the Nix shell) in this
  repo.

### Checks

- `npx openspec validate --all --strict` (2.3.0): 17/17, no warnings.

---

## 2026-12-11 (part 23): add-xml-source-adapter archived

### Done

- PR #30 merged by the user. Archived `add-xml-source-adapter` to
  `openspec/changes/archive/2026-12-11-add-xml-source-adapter/`.
- Synced the delta: new main spec `openspec/specs/xml-source/spec.md`
  (10 requirements, ADDED only, Purpose copied from the delta).
- `docs/sources/xml.md` links to the main spec instead of the change.
- State of the backlog: every remaining active change waits for the
  integration tests against the test tenant; the "Later (no CR yet)" ideas
  need new proposals.

### Checks

- `pwsh ./build/Invoke-Checks.ps1` before the move: all passed (817 tests).
- After the move: `openspec validate --all --strict` 16/16 (9 specs).

---

## 2026-12-11 (part 22): add-xml-source-adapter implemented

### Done

- Branched from `chore/archive-add-json-source-adapter` (PR #29, still open
  then), so the XML PR shows that commit until #29 is merged.
- Re-checked the task list (written before V1): prerequisites held (list
  values convert; the read stage has the `Details.skippedNested` hook from
  JSON). Applied the JSON decisions: `.ps1` file, `read-value-nested`.
- `add-xml-source-adapter` 10/10 in `src/Sources/XmlSource.ps1`:
  - secure `XmlReader` (`DtdProcessing = Prohibit`, no resolver, comments
    and PIs ignored); DTDs as `DtdNotSupported`, malformed files as
    `SourceUnreadable` with line and position;
  - streaming record selection: root children, or a slash-separated
    local-name path from the root (NCName segments, case-sensitive;
    `RecordPathInvalid` for a bad path, a root mismatch or no match);
  - fields: text-only children, `@` attributes, repeated elements as lists
    (empty ones omitted), `xsi:nil` and empty elements as null; local names;
    a namespace clash in one record is `DuplicateFieldName`;
  - nested elements counted and reported through the shared hook;
    `read-value-nested` for mixed records;
  - locators `<file>, record N, line L`, parts `{ record; line }`.
- The shared nested-content warning and report note are now
  format-neutral; JSON docs and test updated.
- Tests: `tests/Unit/Sources/XmlSource.Tests.ps1` (43), fixtures in
  `tests/Fixtures/xml/` (including XXE and billion-laughs, and a locator
  fixture whose fifth record starts on line 88). The XXE test holds the
  target file locked and checks that the error is the DTD refusal, not a
  sharing violation. The end-to-end test writes `tasks.xml`, `tasks.json`
  and `tasks.csv` against mocks: identical values.
- Docs: `docs/sources/xml.md` (new), README (JSON and XML section, file
  types, limitations, reference), profiles, reports, architecture; help,
  manifest and profile-schema descriptions list `xml`.

### Findings

- `R` is a built-in alias of `Invoke-History`: a probe helper named `R`
  never ran and its loop spun on a null reader. Name helpers with a verb.
- `DtdProcessing = Prohibit` raises a plain `XmlException` (no distinct
  type or code), so the DTD case is recognized by its message.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (817 tests, 16/16 OpenSpec).

---

## 2026-12-11 (part 21): add-json-source-adapter archived

### Done

- PR #28 merged by the user. Archived `add-json-source-adapter` to
  `openspec/changes/archive/2026-12-11-add-json-source-adapter/`.
- Synced the delta: new main spec `openspec/specs/json-source/spec.md`
  (10 requirements, ADDED only, Purpose copied from the delta).
- `docs/sources/json.md` links to the main spec instead of the change.

### Checks

- `pwsh ./build/Invoke-Checks.ps1` before the move: all passed (773 tests).
- After the move: `openspec validate --all --strict` 16/16 (8 specs).

---

## 2026-12-11 (part 20): add-json-source-adapter implemented

### Done

- `add-json-source-adapter` 10/10 in `src/Sources/JsonSource.ps1`, one
  registry line, no new dependency:
  - strict `JsonDocument` parse (no comments or trailing commas), a
    strict UTF-8 check first (`SourceEncodingInvalid`), invalid JSON as
    `SourceUnreadable` with a 1-based line and position;
  - record selection: root array, or a dot-separated, case-sensitive
    `recordPath` (`RecordPathRequired`, `RecordPathInvalid`);
  - values: strings unchanged, numbers via `[decimal]::Parse` of the raw
    text (`12.50` keeps its scale), booleans, null; arrays of scalars as
    lists; overflow as `read-number-out-of-range`;
  - read issues `read-record-not-object`, `read-duplicate-property`,
    `read-property-name-empty`, `read-value-nested` (a property that is a
    value elsewhere but nested in this record);
  - nested content: counted in the source info (`Details.skippedNested`),
    added to the read statistics, warned once per property
    (`source-nested-skipped`), and reported as `source.skippedNested` plus a
    note (report schema updated, `reportVersion` stays 1);
  - locators `<file>, $.path[i]` with parts `{ path; index }`.
- Design D6 records these details. Help, manifest description and the
  profile schema descriptions list `json`.
- Tests: `tests/Unit/Sources/JsonSource.Tests.ps1` (49), fixtures in
  `tests/Fixtures/json/`. The end-to-end test writes `tasks.json` and
  `tasks.csv` (`Red;Blue`) with `-Execute -BatchSize 1` against mocks and
  compares the values sent to `Add-PnPListItem`: identical.
  `tests/Unit/ImportEngine.Tests.ps1` used `json` as its example of an
  unsupported profile format; it now uses `parquet`.
- Docs: `docs/sources/json.md` (new), README (common task, file types,
  limitations, reference), profiles, reports, architecture.

### Findings

- `JsonDocument.Parse` accepts invalid UTF-8 inside strings; `GetString()`
  then throws `InvalidOperationException` ("Cannot transcode invalid UTF-8").
  Hence the up-front check.
- `JsonException` positions are 0-based (`LineNumber`,
  `BytePositionInLine`); the message is rewritten to 1-based.
- `"a" + 'b' -f $x` applies `-f` only to `'b'`: the format string needs its
  own parentheses (caught by the warning test).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (773 tests, 16/16 OpenSpec).

---

## 2026-12-11 (part 19): -WhatIf noise fixed

### Done

- Branch `fix/whatif-member-noise` (TODO item, no OpenSpec change: a bug
  fix with no behavior change other than the missing noise).
- `ForEach-Object <Member>` supports ShouldProcess and prints "What if:
  Performing the operation 'Retrieve the value for property ...'" when
  `$WhatIfPreference` is set, which `Import-SPListData -WhatIf` passes down.
  The four remaining uses now use the script block form:
  `src/Core/ValidationStage.ps1`, `src/Reporting/FailedRecords.ps1`,
  `src/SharePoint/SchemaDiscovery.ps1`, `src/Sources/XlsxSource.ps1`.
- Guard: `tests/Unit/Safety/WhatIfOutput.Tests.ps1` parses every `src`
  script and fails on `ForEach-Object`/`%`/`foreach` with `-MemberName` or a
  constant first positional argument. A self-test checks the scanner. With
  the fix stashed it failed on exactly the four sites.
- Also checked: every other ShouldProcess cmdlet `src` calls during a run
  (file writes for reports, journals, profiles) already passes
  `-WhatIf:$false` or is guarded on purpose.

### Rejected

- A behavioral test that captures host output of a `-WhatIf` run: "What
  if:" lines go to the host UI, not a stream, so it would need a child
  process with the PnP mocks loaded outside Pester. The AST guard covers
  the cause.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (723 tests, 16/16 OpenSpec).

---

## 2026-12-11 (part 18): add-mapping-assistance archived

### Done

- PR #25 merged by the user. Archived `add-mapping-assistance` to
  `openspec/changes/archive/2026-12-11-add-mapping-assistance/`.
- Synced the delta: new main spec `openspec/specs/mapping-assistance/spec.md`
  (7 requirements, ADDED only, Purpose copied from the delta).
- `docs/mapping.md` now links to the main spec instead of the change.

### Checks

- `pwsh ./build/Invoke-Checks.ps1` before the move: all passed (684 tests).
- After the move: `openspec validate --all --strict` 16/16 (7 specs).

---

## 2026-12-11 (part 17): add-mapping-assistance implemented

### Done

- `add-mapping-assistance` 13/13, in `src/Core/MappingAssistance.ps1`:
  - Suggestions: `Get-ImportNameSimilarity` (Levenshtein ratio over a
    compact form and a word-preserving form, both transliterated; 1.0 when
    equal after normalization; names under four characters only on
    equality), `Get-ImportMappingSuggestion` (free writable supported
    targets, threshold 0.75, at most 3, sorted by score, display name,
    internal name). Non-interactive runs warn `mapping-suggestion`; the
    report gets an optional `mappingSuggestions` section and a note
    (schema updated, `reportVersion` stays 1).
  - Dialog: `Invoke-ImportMappingDialog` with an injectable prompt;
    production prompt `Read-ImportMappingDecision` (`PromptForChoice` menu,
    numbered list for "Other field"). Answers merge under the parameter
    and profile mapping, then the mapping runs again; origins
    `interactive` and `ignored (interactive)`. `Test-ImportInteractiveHost`
    runs first in `Import-SPListData` (`InteractiveHostRequired`).
  - Preview: `Format-ImportPreview`/`Write-ImportPreview` after
    validation, before the execute confirmation; `-PreviewCount` 1-1000,
    default 10, only with `-Preview` (`OptionInvalid` otherwise).
  - Save profile: `Get-ImportProfileDocument` + `Save-ImportProfile`
    (validated against the profile schema first; overwrite needs
    ShouldProcess; `-WhatIf` writes nothing; UTF-8 without BOM; no
    connection settings, no source path).
  - The reserved-parameter table is empty; its tests inject a test table.
- Design D6 records the implementation details the artifacts left open.
- Tests: `tests/Unit/Core/MappingAssistance.Tests.ps1` (32), including a
  child `pwsh -NonInteractive` run and a save/reload round trip.
- Docs: `docs/mapping.md` § Mapping assistance (the dialog transcript was
  captured from the real console host under a PTY and matches the
  scripted-prompt test); README (common task, troubleshooting row for
  `InteractiveHostRequired`, the reserved-parameters paragraph removed).

### Findings

- `ForEach-Object <MemberName>` honours `-WhatIf` and prints "What if:
  Retrieve the value for property ..." lines. Fixed in the new code; the
  pre-existing uses are a TODO item.
- PSScriptAnalyzer flags a `New-*` function without ShouldProcess even when
  it only builds an object: the builder is `Get-ImportProfileDocument`.
- The `import-command` spec still uses `-Preview` and `-ResumeFrom` as
  examples of reserved parameters. Its requirement and scenarios are
  phrased "while ... is not implemented", so they stay true; no delta.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (684 tests, 16/16 OpenSpec).

---

## 2026-12-11 (part 16): add-import-resume implemented

### Done

- `add-import-resume` 11/12. `src/Core/Resume.ps1` holds the report reading,
  the source and target checks, and the record selection.
  - Engine: `Assert-ImportResume` runs before reading;
    `Select-ImportResumeRecord` runs after reading. The stages after reading
    moved into `Invoke-ImportPipeline`, so "nothing remains" skips the
    connection.
  - Options: report layer between the defaults and the profile.
  - Report: optional `resume` section (schema updated, `reportVersion` stays
    1).
  - Result: `ResumedFrom`.
  - Profile rule against `includeUnknown` and `resumeFrom`.
  - Failed-records detection (`Test-ImportFailedRecordSource`,
    `Remove-ImportFailedRecordColumn`).
  - The reserved-parameter table lost `-ResumeFrom` and `-IncludeUnknown`.
- Design D7 records what the artifacts left open:
  - the report as a defaults layer;
  - all checks before reading;
  - selection by inclusion, keyed on locator parts and not the display text
    (that contains the file name);
  - excluded `Unknown` records listed in the report;
  - failed-records detection for every format;
  - `docs/resume.md` instead of `docs/usage/resume.md`.
- Tests: `tests/Unit/Core/Resume.Tests.ps1` (22). Integration test
  `tests/Integration/ImportResume.Tests.ps1`: it forces a server-side
  failure with a unique `ItCode` conflict that the test creates right before
  the first write. Written, skipped here (no tenant).
- Docs: `docs/resume.md` (new), README (common task, troubleshooting,
  limitations, reference), safety, reports, import-execution, AGENTS layout.

### Benchmark baseline (task 4.1)

`pwsh ./build/Measure-Import.ps1` uses fake PnP, 10,000 CSV records,
batch size 100, and `-Execute`. Machine: pwsh 7.6.9, Ubuntu 26.04.1 LTS,
Intel Core Ultra 5 125U, 14 logical CPUs. Total 45.4 s, about 220
records/s.

| Stage | Seconds | Share |
|---|---|---|
| Read-ImportSource | 7.41 | 16.3% |
| Get-ImportTargetSchema | 0.09 | 0.2% |
| Invoke-ImportMapping | 0.10 | 0.2% |
| ConvertTo-ImportValue | 20.83 | 45.9% |
| Test-ImportRecord | 1.86 | 4.1% |
| Start-ImportJournal | 1.64 | 3.6% |
| Write-ImportRecord | 4.12 | 9.1% |
| New-ImportRunOutput | 0.82 | 1.8% |
| Write-ImportReport | 2.98 | 6.6% |

The rest is outside the stages (module calls, summary). The script also
runs in the Nix dev shell (`nix develop path:. -c pwsh
./build/Measure-Import.ps1 -Count 1000`: 157 records/s, with a larger
start-up share). The obvious lever is conversion (about 2 ms per record). A
real import spends more time in SharePoint round trips, so nothing is
optimized yet (TODO P2 item).

### Findings

- In this repo's Pester setup, a mock of `Add-PnPListItem` defined in a test
  file sees neither `$Values` nor `$PesterBoundParameters`. `-Values` is
  probably a dynamic parameter. Use `Register-PnPMock`'s own mock, which
  records the parameters, and read them with `Get-PnPMockCall`.
- A top-level `BeforeEach` in a test file fails in Pester 6 ("not supported
  in root"). Wrap the blocks in an outer `Describe`.
- The CSV locator part is `line`; XLSX uses `worksheet` and `row`.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (653 tests, 16/16 OpenSpec).

## 2026-12-11 (part 15): raise-minimum-powershell-version archived

- PR #22 merged. Archived to
  `openspec/changes/archive/2026-12-11-raise-minimum-powershell-version/`;
  synced "Supported PowerShell versions" into
  `openspec/specs/import-command/spec.md` (now 13 requirements).
- Checks: `openspec validate --specs` 6/6; `pwsh ./build/Invoke-Checks.ps1`
  all passed.
- Remaining work that needs no tenant: Phase 3 (`add-mapping-assistance`,
  `add-import-resume`) and V2/V3 sources (`add-json-source-adapter`,
  `add-xml-source-adapter`).

## 2026-12-11 (part 14): raise-minimum-powershell-version

### Done

- Proposed and implemented `raise-minimum-powershell-version` (8/8).
  `import-command` gets the requirement "Supported PowerShell versions".
- `src/SPListImport.psd1` `PowerShellVersion = '7.4.6'`; unit test in
  `tests/Unit/Manifest.Tests.ps1` pins it (verified it fails on `7.4`).
- `build/Invoke-Checks.ps1` exits 1 with one message below 7.4.6 (verified
  by temporarily raising the threshold to 99.0.0).
- README requirements + troubleshooting row, CONTRIBUTING, AGENTS.

### Findings

- `#Requires -Version 7.6.99` does not stop a script on 7.6.9: `#Requires`
  compares only major.minor. A manifest `PowerShellVersion` does compare the
  patch level ("requires a minimum PowerShell version of '7.6.99'"). So the
  `#Requires -Version 7.4` lines stay, each with a comment.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all passed (633 tests, 17/17 OpenSpec).

## 2026-12-11 (part 13): reject-unimplemented-parameters archived

### Done

- PR #20 merged. Archived `reject-unimplemented-parameters` to
  `openspec/changes/archive/2026-12-11-reject-unimplemented-parameters/`.
  Synced its two ADDED requirements ("Reserved parameters fail until
  implemented", "Reserved parameters are marked in the help") into
  `openspec/specs/import-command/spec.md` (now 12 requirements).
- `docs/import-execution.md` § Continue on error: records not attempted
  after a stop are still counted `Valid` in the result object but are
  `NotProcessed` in the report. The log message ("stay Valid") is unchanged,
  because it describes the result object.

### Checks

- `openspec validate --specs`: 6/6 passed.
- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (16/16 OpenSpec items).

## 2026-12-11 (part 12): reject-unimplemented-parameters

**Context:** the user merged #18 and #19 ("merged; weiter!"). The session
proposed `reject-unimplemented-parameters` (the P1 item found while writing
the user guide), the user ran `/openspec-apply-change`. Branch
`feat/reject-unimplemented-parameters`.

### What was built

- `src/Core/ReservedParameters.ps1`: `$script:ReservedImportParameters`
  (parameter → feature) and `Assert-ImportParameterImplemented`, called as
  the first statement of `Import-SPListData`.
- Help: each reserved parameter starts with "Not implemented yet: using it
  stops the run."
- `tests/Unit/Core/ReservedParameters.Tests.ps1` (15 tests): each parameter,
  several at once, no values in the message, empty `-ResumeFrom`,
  `-Preview:$false`; through the cmdlet: no profile read, no source read, no
  PnP call, no report directory; help marker equals the table.
- README (Limitations, troubleshooting), `docs/safety.md` (re-runs).
- Hand-over tasks: `add-mapping-assistance` 4.3, `add-import-resume` 2.6.

### Decisions

- Hard error over a warning: a warning would not stop `-ResumeFrom -Execute`
  from creating duplicates.
- Keep the parameters declared (skeleton D3) instead of removing them: a
  removed parameter gives PowerShell's bare "parameter not found".
- The spec requirement was split in two (behavior; help marker) because
  strict validation flags requirements over 500 characters.

### Pitfall

- `$PSBoundParameters` is a generic dictionary: PowerShell does not expose
  `IDictionary.Contains` on it ("Cannot find an overload for Contains"). Use
  `.Keys -contains` (works for hashtables too).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (632 tests).

---

## 2026-12-11 (part 11): User guide in the README

**Context:** while #18's CI ran, the user asked (in German) for "a CR for
documentation; I want a good guide, the README is fine". Read as: a pull
request with a user guide in `README.md`. README prose is TODO-only work
(CONTRIBUTING), so no OpenSpec change. Branch `docs/user-guide`, stacked on
`chore/jsonschema-spike` (#18) to avoid TODO/handoff conflicts.

### What changed

- `README.md` rewritten as a user guide: how it works, requirements,
  installation, app registration, first import step by step (dry run,
  reading the output, real import, checking the report), common tasks
  (manual mapping, culture/date formats, people/lookups/terms, worksheets
  and CSV quirks, duplicate detection, profiles, unattended runs, scripting
  with the result object), statuses and report files, troubleshooting,
  limitations, reference docs.
- Every claim was checked against `docs/*` and the code.

### Found while writing

- The old quick start could not work: `Import-Module ./src/SPListImport.psd1`
  fails without PnP.PowerShell/ImportExcel on the module path, and the
  examples lacked `-ClientId` (`ClientIdRequired`).
- Progress output (field overview, mapping table, issues) is on the
  information stream, hidden by default: the guide uses
  `-InformationAction Continue`.
- `-InteractiveMapping`, `-Preview`, `-SaveProfile`, `-ResumeFrom`,
  `-IncludeUnknown` are accepted and ignored. New TODO item: reject them
  until implemented. The README says they have no effect.
- In the report, valid records not attempted by a real import are
  `NotProcessed`; `docs/import-execution.md` says they "stay Valid" (true for
  the result object counts). The guide follows the report.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.

---

## 2026-12-11 (part 10): JsonSchema.Net spike on pwsh 7.4

**Context:** after PR #17 the user said "Go" without picking an item. The
session took the remaining tenant-free P1 item, the JsonSchema.Net spike.
PR creation failed with HTTP 500 from GitHub for several minutes
(status page green); after the user merged #17 it worked (#18).

### Findings

- Bundled JsonSchema.Net per pwsh release (from
  `src/Microsoft.PowerShell.Commands.Utility/Microsoft.PowerShell.Commands.Utility.csproj`
  at each tag): 7.4.0 → 5.2.6; 7.4.1-7.4.5 → 5.2.7; 7.4.6-7.4.22 → 7.0.4;
  7.6.0-7.6.9 → 7.4.0. The "7.0.0" in earlier notes is the assembly version.
- PnP.PowerShell 3.5.0 declares `PowerShellVersion = '7.4.0'`, so it does
  not force a higher minimum.
- CI job `oldest-pwsh` (pinned pwsh 7.4.6 tarball, SHA-256 checked):
  617/617 unit tests pass and `build/Test-ImportProfiles.ps1` gives the
  expected result for every fixture. The validator works unchanged on
  JsonSchema.Net 7.0.4.

### Decisions and rejected alternatives

- Running pwsh 7.4 locally (downloaded tarball) was blocked by the
  permission check; the test runs in CI instead, which also keeps it running.
- Untested: 7.4.0-7.4.5 (JsonSchema.Net 5.x). Recommended follow-up: an
  OpenSpec change raising the minimum to 7.4.6 (runtime support needs a
  change). Rejected: a `Test-Json` fallback (first error only; worse
  messages for a few old patch releases).

### Checks

- CI on #18: `checks` and `oldest-pwsh` pass.

---

## 2026-12-10 (part 9): CI in GitHub Actions

**Context:** the user merged PR #16 (`c8f586c`) and said "merged, weiter!"
("go on") without choosing between the tenant run, CI and Phase 3. The tenant
work cannot be done from here, so the session took CI, the remaining
tenant-free P1 item. Work is on `chore/ci`.

### What was built

- `.github/workflows/checks.yml`: one job on `ubuntu-24.04` (30 min timeout),
  `permissions: contents: read`, a concurrency group that cancels superseded
  runs. Steps: checkout, install Nix (`cachix/install-nix-action`), cache
  `.modules/` and `~/.npm`, then inside `nix develop`: `npm ci`,
  `build/Install-Dependencies.ps1`, `build/Invoke-Checks.ps1`.
- Third-party actions are pinned to full commit SHAs (tag in a comment).
- `AGENTS.md`: workflow in the layout and `.github/**` in the
  hand-authored table. `CONTRIBUTING.md`: CI runs the same script; do not
  merge a PR whose check is red; CI never runs integration tests.

### Decisions

- **Nix over `setup-pwsh`:** the dev shell already pins pwsh and Node via
  `flake.lock`, so CI runs exactly what developers run. Rejected: installing
  pwsh/Node with separate actions (a second set of version pins to keep in
  step).
- No secrets and no tenant access in CI; the integration tests stay opt-in.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed.
- The workflow YAML could not be validated locally (no parser in the dev
  shell); the PR's first run validates it.

---

## 2026-12-10 (part 8): add-import-safety-guarantees implemented

**Context:** the user merged PR #15 (`927dd4d`) and said "done; weiter"
("go on"). (An earlier "merged" came before the merge; the session checked
`gh pr view` and waited.) Work is on `feat/import-safety`.

### What was built

- Engine: the ShouldProcess action adds "(the list already has N item(s);
  duplicate detection is off ...)" when the list has items and
  `duplicateCheckFields` is empty.
- Profiles: `execute` gets the dryRun message; secret pattern gains
  `accesskey`, `privatekey`.
- Mapping: messages for the `Attachments` field say attachments are not
  supported (explicit mapping: error; name match: warning).
- Report: `usersAdded` (schema + note).
- Reporting: `New-Item`/`Remove-Item` with `-WhatIf:$false -Confirm:$false`.
- `tests/Unit/Safety/ImportSafety.Tests.ps1` (25 tests),
  `tests/Integration/ImportSafety.Tests.ps1` (snapshot of all field values,
  20 records; not run) + README section, `docs/safety.md`, README status and
  documentation links, profiles doc, AGENTS doc list. 617 unit tests pass.

### Decisions (recorded in design.md implementation notes)

- D1 allow-list per file (UserResolver holds `New-PnPUser` and the
  people-picker `Invoke-PnPSPRestMethod`), not "only `src/SharePoint/`".
- D4 message templates not built: superseded by import-reporting D5 (no
  values in messages at all; opt-in per issue field).
- Library scenario reworded: stop when the list is read, before any record
  is converted, validated or written (stage order reads the source first).
- Attachments: two scenarios added.

### Problems found and fixed

- `-WhatIf` propagated `$WhatIfPreference` into report housekeeping.
- Declining the prompt cannot be driven through a host in Pester; a C#
  `ICommandRuntime` test double answers `ShouldProcess` and records the
  question.
- Engine tests mock schema discovery without `List`: the item count is read
  null-safely.

## 2026-12-10 (part 7): add-import-reporting implemented

**Context:** the user merged PR #14 (`6e63d99`) and said "all merged; go!".
Work is on `feat/import-reporting`.

### What was built

- `schemas/import-report.schema.json` (2020-12, `reportVersion` 1; if/then
  rules: an aborted run needs a reason, `Created` needs an item ID).
- `src/Reporting/ReportFiles.ps1`: `New-ImportRunId`,
  `Initialize-ImportRunIdentity`, `New-ImportRunFile` (CreateNew; new suffix
  only for the run's first file, else `ReportFileExists`), CSV helpers.
- `src/Reporting/ImportReport.ps1`: model (`New-ImportReportModel`, options
  allowlist, `sourceValue` opt-in, counts and notes), JSON/CSV/XLSX
  renderers (EPPlus directly, fixed widths, filters, frozen header), journal
  (`Start-`/`Add-`/`Stop-ImportJournal`, `Read-ImportJournal`,
  `Complete-ImportLeftoverJournal`).
- `src/Reporting/ReportStage.ps1`: `Write-ImportReport` (summary line,
  "Report file:" lines, deletes the journal after success).
- Engine: run identity at start, leftover journals rendered before reading,
  try/catch from reading on (Aborted report, rethrow), journal before the
  writer; result gains `RunId` and `ReportFiles`. The writer journals each
  chunk. The failed-records file is now `<runId>.failed.csv`.
- Tests: `tests/Unit/Reporting/ImportReport.Tests.ps1` (31); EndToEnd test
  enabled; 592 pass, none skipped. `docs/reports.md` (its example JSON is
  validated by a test).

### Decisions (recorded in design.md implementation notes)

- Two spec overlaps with import-execution resolved by rewording: the
  failed-records file is the report's failed CSV and keeps source values (new
  requirement "Failed-records file holds source values"); the dry run shows
  converted values only with `-IncludeValuesInReport`.
- `NotProcessed` status for records without an outcome (aborted, or left
  `Valid` after a real import); `notes` added to the JSON shape.
- Failures before reading (source/site checks) write no report.

### Problems found and fixed

- EPPlus 4 indexers `Cells[r, c]` fail from PowerShell; addresses via
  `ExcelCellBase.GetAddress`.
- Reading a journal while holding it with `FileShare.None` failed with a
  second handle; it is read through the locked stream.
- `-InformationAction SilentlyContinue` does not stop `6>&1` from capturing
  information records; the test uses `Ignore` to prove the routing.
- Unit tests that called `Import-SPListData` without `-ReportDirectory`
  wrote into the repo's `./reports` (git-ignored); the test environment now
  sets `PSDefaultParameterValues` to the TestDrive.

## 2026-12-10 (part 6): add-dry-run-and-import-execution implemented

**Context:** the user merged PR #13 (`869077d`) and said "merged; go". Work
is on `feat/import-execution`.

### What was built

- `src/SharePoint/WriteStage.ps1` (stub replaced): `Write-ImportRecord`
  (Valid records in source order, chunks of `batchSize`, progress,
  `continueOnError`, summary "Created X item(s); Y failed; Z unknown." and
  the Unknown warning), `Write-ImportRecordChunk` (batch or, for
  `batchSize` 1, single `Add-PnPListItem`), `Resolve-ImportBatchOutcome`
  (maps `-Details` to records in queue order), JSON helpers on
  `System.Text.Json`, `Test-ImportTransportError`.
- `src/Reporting/FailedRecords.ps1`: `Write-ImportFailedRecord`,
  `New-ImportReportFile` (`CreateNew`, `-n` suffix).
- `src/Reporting/RunOutput.ps1`: `New-ImportRunOutput` (`Context.Output`:
  counts, mapping, records with values and issues) and
  `Write-ImportRunSummary` (dry run only).
- Engine: after validation, with `-Execute` and `ShouldProcess`:
  `Complete-ImportUserResolution` → `Write-ImportRecord` →
  `Write-ImportFailedRecord`; then the output; the result has
  `FailedRecordsPath`. Records carry `ItemId`.
- Tests: `tests/Unit/SharePoint/ImportExecution.Tests.ps1` (25),
  `tests/Unit/DryRun.Tests.ps1` (3, through `Import-SPListData`, every PnP
  write cmdlet mocked to throw; the dry run and a mocked real run give the
  same invalid records). Engine tests mock the output steps. 560 pass.
- `tests/Integration/ImportExecution.Tests.ps1` + README section: imports 3
  records (1 invalid) with `-Execute -BatchSize 2`, checks the created IDs
  and that pre-existing items are unchanged. **Adds items.** Not run.
- `docs/import-execution.md` (not `docs/usage/`, like the other user docs);
  AGENTS.md doc list.

### Decisions (recorded in design.md implementation notes)

- `WriteStage.ps1` instead of `ListWriter.psm1`.
- D1 exception: in a dry run `Invoke-PnPSPRestMethod` is allowed for the
  read-only people-picker POST only.
- Outcome rules: detail count ≠ record count → all Unknown; 2xx with ID →
  Created; 2xx without ID → Unknown; ≥ 400 → Failed (message from
  `ResponseJson`, else the `BatchResult`s in order); `Invoke-PnPBatch`
  throwing → chunk Unknown; queueing error → chunk Failed; `batchSize` 1:
  transport error → Unknown, other errors → Failed.
- Failed-records columns joined with `; ` (codes) and ` | ` (messages); a
  source column named like a fixed column gets ` (source)`.

### Problems found and fixed

- `ConvertFrom-Json` fails on JSON with both `Id` and `ID` (keys are
  case-insensitive); SharePoint's item JSON has both. Switched to
  `System.Text.Json` (`JsonDocument`).
- `$error` is an automatic variable (renamed); `[byte[]]` concatenation
  needed a cast; trailing blank lines failed `git diff --check`.
- Pester: in `DryRun.Tests.ps1` a mock of `Get-PnPField` did not bind its
  parameters (they arrive in `$args`), so a `-ParameterFilter` on
  `$Identity` never matched; and `GetNewClosure()` hides
  `$PesterBoundParameters`. The mock dispatches on `$args -contains
  '-Identity:'` and uses `$script:` state instead.
- `ListPipeBind` exposes no readable ID; the test asserts `-List` is passed.

### Open

- Task 1.1 (tenant spike: does `ResponseJson` contain the item `Id`?) and
  5.1 (integration test). Archive after both.

## 2026-12-10 (part 5): add-record-validation implemented

**Context:** the user merged PR #12 (`2cb77f5`) and said "weiter" ("go
on"). Work is on `feat/record-validation`.

### What was built

- `src/Core/ValidationStage.ps1` (stub replaced): `Assert-ImportValidationSetting`
  (import-level checks), `Test-ImportRecordValue` (required, text length,
  Choice fill-in length, number range), `Test-ImportUniqueValue` (in source,
  all duplicates invalid, naming the other rows; against the list),
  `Test-ImportDuplicateRecord` (opt-in `possible-duplicate`),
  `ConvertTo-ImportComparisonKey`, `Get-ImportListItemMatch` (CAML `<In>`,
  500 values per query), and `Test-ImportRecord` (statuses and the summary
  line "Validated N record(s): x valid, y invalid, z empty.").
- Schema discovery: the list object carries `ItemCount`.
- Tests: `tests/Unit/Core/RecordValidation.Tests.ps1` (33; every test also
  asserts that no write cmdlet was called).
- `tests/Integration/RecordValidation.Tests.ps1` + README (new test field
  `ItCode`, unique); not run.
- `docs/validation.md`; links from `docs/conversion.md`; AGENTS.md doc list.

### Decisions (recorded in design.md implementation notes)

- **Spec reworded** ("Required fields must be mapped"): the delta said the
  import stops; the archived column-mapping spec lets a dry run continue.
  Now a real import stops, and a dry run gives every non-empty record
  `required-value-missing`, so it shows them as invalid. Rejected: stopping
  the dry run (loses the record results), and leaving records valid
  (misleading).
- Writable/required checks stay in validation as safety nets with their own
  error IDs, although mapping already stops those runs.
- No `required-value-missing` on a field whose value failed to convert.
- Text fields without `MaxLength` use 255.
- `ValidationStage.ps1` instead of the planned `ValidationEngine.psm1`.
- Duplicate check against the list also skipped (warning) for a multi-value
  first field; an unmapped `duplicateCheckFields` entry stops the run.

### Problems found and fixed

- Options are read-only: tests pass `Execute` through the bound parameters.
- `$_.Issues.Code` on an empty list fails under StrictMode; counted with
  `Where-Object` instead.
- Unwrapping a `[pscustomobject]` to `PSObject.BaseObject` drops its note
  properties (lookup values lost `LookupId`); only real .NET objects are
  unwrapped now.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 532 passed,
  0 failed, 1 skipped; OpenSpec validate passed).

---

## 2026-12-10 (part 4): add-field-resolvers implemented

**Context:** the user merged PR #11 (`cdc0015`) and said "weiter!" ("go
on!"). Work is on `feat/field-resolvers`.

### What was built

- `src/Converters/ResolverCache.ps1`: per-run cache (`Entries` for value
  resolutions, hits and misses; `Data` for site users, groups, lookup
  indexes, term sets), the resolver contract (`-Values -Field -Settings` →
  one `New-ImportResolution` per value), `Invoke-ImportResolution`,
  the shared converter `ConvertTo-ImportResolvedFieldValue`, and phase 1
  `Initialize-ImportResolution` (distinct items per resolver field).
- `src/Converters/UserResolver.ps1`: identifier check, site users
  (`Get-PnPUser`), people picker (`Invoke-PnPSPRestMethod`,
  `clientPeoplePickerResolveUser`), site groups (`Get-PnPGroup`), selection
  group (`Get-PnPGroupMember`), pending users, and
  `Complete-ImportUserResolution` (`New-PnPUser`, real import only).
- `src/Converters/LookupResolver.ps1`: key field from `lookupKeyFields` or
  the display field; prefetch ≤ 5,000 items; CAML `<In>` batches of 500.
- `src/Converters/TaxonomyResolver.ps1`: term group lookup, term tree
  flattening with ancestor chains, anchor filter, label/path/GUID matching.
- Registry: `-Resolver` parameter and six built-in resolver registrations.
  Settings: `LookupKeyFields` and `Cache`. Stage: phase 1 before the record
  loop. Engine: `Complete-ImportUserResolution` after confirmation, before
  `Write-ImportRecord`; context key `UserAdditions`.
- Tests: `tests/Unit/Converters/FieldResolvers.Tests.ps1` (78); engine test
  checks the ensure step's position and that a dry run skips it. The
  `User` stand-in in `SchemaDiscovery.Tests.ps1` is gone.
- `tests/Integration/FieldResolvers.Tests.ps1` + README section (new env
  vars `SPLISTIMPORT_IT_USER`, `SPLISTIMPORT_IT_TERM`); not run.
- `docs/resolvers.md`; `docs/conversion.md` links to it; AGENTS.md doc list.

### Decisions (recorded in design.md implementation notes)

- Resolution runs in the conversion stage through the registry, not in
  validation. It is still before any write and in dry runs. Rejected: a
  separate resolver stage (the registry already gives per-type dispatch).
- Only exact people-picker matches count, so an unknown address is
  `user-not-found`, never `user-ambiguous` because of similar suggestions.
- Group names match ignoring case.
- Lookup lists must be in the connected site (`LookupListNotFound`
  otherwise); other subsites are a documented V1 limitation.
- The non-indexed key warning is a run warning, once per field.
- Paths match the end of a term's path; a label is a one-segment path.
- A user who cannot be added makes the record `Failed`
  (`user-ensure-failed`); `UserAdditions` is for the report change.

### Problems found and fixed

- Pester 6 rejects `BeforeEach` at the file root: the mocks moved into a
  `Register-ResolverMock` helper called from each `Describe`.
- `$x = if (...) { @() }` assigns `$null`, not an empty array; fixed with
  `@(if ...)` and explicit assignments.
- A function returning `, $array` wrapped in `@(...)` by the caller gave a
  one-element array of arrays (term records); it now returns the items.
- `$matches` was used as a variable name (automatic variable); renamed.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 499 passed,
  0 failed, 1 skipped; OpenSpec validate 16 passed).

---

## 2026-12-10 (part 3): add-value-converters archived

**Context:** the user merged PR #10 (`7a95cc6`) and said "go". Work is on
`chore/archive-value-converters`.

### What was done

- **Spec rewording before the sync** (decision taken by the assistant,
  flagged in the PR): the delta requirement "Unsupported field types" said
  the dry run lists the field and every record gets `unsupported-field-type`.
  Through the real pipeline that cannot happen, because column-mapping
  ("Invalid manual mappings stop the run") stops the run first and never
  matches such a field automatically. The requirement now says the mapping
  stops the run, and that `unsupported-field-type` applies if a value still
  reaches conversion. Two scenarios replace the old one; both are covered by
  existing tests (`ColumnMapping.Tests.ps1`, `ValueConversion.Tests.ps1`).
  Rejected: keeping the old wording (a promise the pipeline cannot keep), or
  dropping the conversion error (it is a cheap safety net).
- **Sync:** new main spec `openspec/specs/value-conversion/spec.md`
  (20 requirements, 32 scenarios; Purpose copied from the delta).
  `openspec validate --specs`: 6 passed, 0 failed.
- **Archive:** `openspec archive add-value-converters --skip-specs --yes`
  → `openspec/changes/archive/2026-12-10-add-value-converters/`.
- `docs/conversion.md`: spec link points to the main spec; the unsupported
  types bullet explains the mapping stop.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed (Pester 421 passed, 0 failed, 1 skipped; OpenSpec validate 16 passed).

---

## 2026-12-10 (part 2): add-value-converters implemented

**Context:** the user merged PR #9 (`329d388`) and said "Go". Work is on
branch `feat/value-converters`, applied with `/openspec-apply-change`. All 12
tasks are done. No user questions were needed.

### What was built

- `src/Converters/ConverterRegistry.ps1`: entries `{ Type, Converter,
  RequiresConnection }`, `Get-ImportValueConverter`, and the built-in
  registrations by command name (load-order independent).
- `src/Converters/ValueConversion.ps1`: `New-ImportConversionIssue`,
  `New-ImportConversionResult`, `New-ImportConversionSetting`,
  `ConvertTo-ImportInvariantText`, `Get-ImportValueItem` and the dispatcher
  `ConvertTo-ImportFieldValue` with the shared rules.
- One file per converter: Text/Note, Number/Integer/Currency, Boolean,
  DateTime, Choice/MultiChoice, URL.
- `ConversionStage.ps1`: replaces the stub. It converts each non-empty record
  into `Record.Values`, adds issues to the record, and writes a summary on the
  information stream (tag `Conversion`).
- `SourceRecord.ps1`: records have `Values`; `Add-SourceRecordIssue` takes an
  optional `-Value`.
- Tests: `tests/Unit/Converters/ValueConversion.Tests.ps1` (137 tests): every
  example of the task list and the spec, plus the stage over 100 records with
  one bad value. Two existing tests no longer replace built-in converters
  with stand-ins (SchemaDiscovery now registers only a `User` stand-in;
  ColumnMapping no longer registers `Text`).
- `docs/conversion.md`; every issue code in it was checked to exist in the
  code and in a test.

### Decisions (recorded in design.md implementation notes)

- Contract parameter `-Settings` instead of `-Context` (the engine already
  has a `$Context` hashtable).
- Shared rules in the dispatcher, so converters see only non-null scalars or
  item arrays.
- Output shapes: `[double]`, `[int]`, `[bool]`, UTC ISO strings,
  `[string[]]`, and `"address, description"` for URLs.
- Integer values outside the 32-bit range are `number-invalid` (not in the
  spec text; SharePoint Integer fields are 32-bit).
- **Spec overlap, flagged for the user:** `unsupported-field-type` can only
  be reached directly, because column-mapping already stops a run on a
  manual mapping to an unsupported field and never maps one automatically.
  Kept as a safety net; the spec scenario holds at converter level.

### Problems found and fixed

- `@( @('Text','x') ... )` on separate lines flattened into one string array,
  so the first registrations were keyed by single letters. Replaced with an
  ordered hashtable.
- `'MultiChoice' -match 'Multi$'` is false; the multi-value check names
  `MultiChoice` explicitly.
- .NET `ParseExact` with `K` silently assumes the machine offset when the
  text has none; offset patterns now require a trailing offset.
- A PowerShell `[decimal]'1234567890.1234567'` cast goes through double and
  loses the digits; tests use `[decimal]::Parse`.
- PSScriptAnalyzer: literal NBSP characters in a regex (now `\u` escapes),
  `PSReviewUnusedParameter` on the contract's `-Settings` (suppressed with a
  justification), and the plural noun `New-ImportConversionSettings`
  (renamed).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 421 passed,
  0 failed, 1 skipped (end-to-end). OpenSpec strict validation 16/16.

## 2026-12-10: add-column-mapping archived

- PR #8 was merged (`f95c642`). `add-column-mapping` was archived to
  `openspec/changes/archive/2026-12-10-add-column-mapping/` on branch
  `chore/archive-column-mapping`.
- **Spec sync:** ADDED-only delta, so a new main spec
  `openspec/specs/column-mapping/` (9 requirements, 17 scenarios, counts
  match the delta). `openspec validate --specs --strict`: 5/5 pass.
- `docs/mapping.md` now links to the living spec.
- **Fix:** three headings in this log (parts 5, 6 and 7) had lost their
  `## 2026-12-09 (part N)` prefix in commit `c667f91` and read only
  `: <title>`. Restored, with the part numbers from `HANDOFF.md`.

## 2026-12-09 (part 9): add-column-mapping implemented

**Context:** the user merged PR #7 (`0b47596`). Work is on branch
`feat/column-mapping`, applied with `/openspec-apply-change`. All 11 tasks
are done. No user questions were needed.

### What was built

- `src/Core/MappingEngine.ps1`: `ConvertTo-ImportNormalizedName` (design D2)
  and `Invoke-ImportColumnMapping`, a pure function over source field names,
  field descriptors and the manual mapping. It returns
  `{ Rows, Issues, HasErrors, HasRunErrors }`.
- `src/Core/MappingStage.ps1`: `Invoke-ImportMapping` (pipeline stage 3) and
  `Format-ImportMappingTable`.
- `src/Sources/SourceStage.ps1`: the read stage stores the source field names
  (`Get-<Format>SourceInfo`) in `Context.SourceFields`, so a column that is
  empty in every record still takes part in the mapping.
- `src/Core/Options.ps1`: `run.mappingOrigin` records per source field whether
  the manual mapping came from the profile or the parameter.
- `tests/Unit/Core/ColumnMapping.Tests.ps1`: 45 tests on hand-built
  descriptors: normalization cases from the task list, each automatic-stage
  scenario, ambiguity, conflict, override, ignore, parameter over profile,
  each run error, the missing-source warning, coverage severities, the table
  (rows, order, origins), determinism with five shuffled descriptor orders,
  and the stage through `Import-SPListData` with `ConvertTo-ImportValue`
  mocked and asserted not to run.
- `docs/mapping.md`; its normalization table and mapping table example
  match the tests (the example table was rendered from the engine).

### Decisions (recorded in design.md implementation notes)

- **Two stop points.** The spec says invalid manual mappings stop "the run"
  before conversion, but coverage errors stop "before writing". So
  `MappingInvalid` is thrown in every run, dry run included, and lists all
  invalid entries. `MappingIncomplete` is thrown only with `-Execute`, so a
  dry run still shows the whole picture (table, warnings, errors).
  Rejected: stopping the dry run on a missing required field; the user then
  could not see the rest of the mapping.
- **Ambiguous and conflict are warnings.** The columns are left out (FR-04),
  the run goes on. Rejected: making them errors, which would block imports of
  the other columns for a column the user may not care about.
- **Extra origins** `ambiguous`, `conflict` and `unmapped`, so every table
  row explains itself.
- **`.ps1`, not `MappingEngine.psm1`:** the proposal named a `.psm1`
  (req-de.md §4); every stage is a dot-sourced `.ps1` (skeleton D1). The
  proposal's Impact line was updated.

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all checks passed; Pester 284 passed,
  0 failed, 1 skipped (the end-to-end test, until all V1 stages exist).
  OpenSpec strict validation 16/16.
- PSScriptAnalyzer first flagged `PSUseShouldProcessForStateChangingFunctions`
  on `New-ImportMappingIssue` and `New-ImportMappingRow`; suppressed with a
  justification, as for `New-ImportError`.

## 2026-12-09 (part 8): add-sharepoint-connection-and-schema-discovery implemented

**Context:** the user merged PR #6. Work is on branch
`feat/sharepoint-schema-discovery`, applied with `/openspec-apply-change`.
13 of 14 tasks are done.

### User decisions (asked mid-implementation)

| Question | Answer |
|---|---|
| SharePoint has no Windows time zone ID; how to get one? | mapping table in this change (recommended) |
| Integration test 3.1 without a tenant | write it opt-in and leave the task unchecked until it has run |
| Task 1.6 report scan before reporting exists | split: streams and errors here; report files in add-import-reporting task 3.1 |

### Probes (PnP.PowerShell 3.5.0, pwsh 7.6.9)

- `Microsoft.SharePoint.Client.TimeZone` has only `Description`, `Id` and
  `Information`, so no Windows ID. Both designs (this one and
  value-converters D6) had assumed one.
- `BasePermissions` can be built and `.Set()` in tests.
- `PnPConnection.Url` has a non-public setter; the mocks set it through
  reflection.
- `Get-PnPList` has `-Includes`; `Get-PnPConnection` throws
  `InvalidOperationException` when not signed in.
- `Grant-PnPAzureADAppSitePermission` is now an alias of
  `Grant-PnPEntraIDAppSitePermission`.
- **tzdata:** this system has no IANA `backward` aliases. Seven Windows IDs
  (India, US Eastern, FLE, Greenland, Myanmar, Nepal, Argentina) did not
  resolve until an alias fallback was added. All 92 table entries resolve
  now (unit test).
- **Time zone table sources** (fetched by a web-fetch sub-agent): the
  PnP.Framework `Enums/TimeZone.cs` enum (SharePoint IDs) and Microsoft
  Learn "Default time zones" (Windows IDs). The pairing was hand-reviewed.
  Entries 7 (Minsk), 16 (Midway/Samoa), 30 (Mid-Atlantic), 46
  (Novosibirsk) and 92 (Kamchatka) are the least certain. The offset check
  (`SiteTimeZoneMismatch`) catches a wrong entry at run time.

### Implementation (details in the design.md implementation notes)

- **Code:**
  - `src/SharePoint/Connection.ps1` and `SchemaDiscovery.ps1`; the
    skeleton's `SchemaStage.ps1` was removed.
  - Data files `ExcludedFields.psd1` and `SiteTimeZones.psd1`.
  - `src/Converters/ConverterRegistry.ps1`, minimal, extended later by
    value-converters.
- **Engine:** `Assert-ImportTargetSite` runs with the other early checks.
  The context gains `AuthenticationMethod`.
- **Descriptors:** built from the field properties plus `SchemaXml`, not
  from typed CSOM objects. Taxonomy fields are untyped in plain CSOM, and
  the tests stay simple.
- **Permission:** a missing add permission stops a real import in schema
  discovery, before conversion and before the confirmation prompt.
- **PnP mocks fixed:** mock bodies made with `GetNewClosure()` could not
  see `$PesterBoundParameters`, so recorded parameters were empty. This was
  a hidden bug in the earlier `Get-PnPList`/`Get-PnPField` mocks; nothing
  checked their parameters until now. State now lives in the helper module
  (`Get-PnPMockState`).
- **Existing tests adapted:**
  - Engine tests now run with a current connection to the site, so the
    expected stage order shows `Get-PnPConnection` instead of
    `Connect-PnPOnline`.
  - The parameter test's mock connection gets a `Url`.
- **Other changes aligned:**
  - value-converters design D1/D6 and task 1.1 (registry file, the
    `TimeZoneInfo` comes from schema discovery);
  - import-reporting task 3.1 (report-file secret scan after a certificate
    login).

### Checks

- `Invoke-Checks.ps1`: all pass (239 tests passed, 1 skipped as pending;
  lint clean).
- `tests/Integration` without configuration: 18 skipped, 0 failed.

### Open

- Task 3.1: run `tests/Integration/SchemaDiscovery.Tests.ps1` against a real
  test list. It needs the integration environment (TODO P1, user). Until
  then the change is not archived.

## 2026-12-09 (part 7): add-import-profiles archived

- PR #5 was merged (`2d739aa`). `add-import-profiles` was archived to
  `openspec/changes/archive/2026-12-09-add-import-profiles/` on branch
  `chore/archive-import-profiles`.
- **Spec sync:** ADDED-only delta, so a new main spec
  `openspec/specs/import-profiles/` (11 requirements, 14 scenarios, counts
  match the delta). `openspec validate --specs --strict`: 4/4 pass.
- `docs/profiles.md` now links to the living spec.

## 2026-12-09 (part 6): add-import-profiles implemented

**Context:** the user merged PR #4. Work moved to branch
`feat/import-profiles`, and `/openspec-apply-change add-import-profiles` was
run (10/10 tasks).

### Done

- **Schema:** `schemas/import-profile.schema.json` (2020-12, no `$ref`, no
  `anyOf`).
- **Validator** in `src/Core/ImportProfile.ps1`:
  - `Test-ImportProfileContent`, `Test-ImportProfile` and the stricter
    `Read-ImportProfile`.
  - `ProfileInvalid` lists every error in its message, and also as
    `Exception.Data['ProfileErrors']`.
- **Fixtures:** `tests/Fixtures/profiles/valid` (4 files) and `invalid` (14
  files).
- **Tests:** `tests/Unit/Core/ImportProfile.Tests.ps1` covers:
  - a contract test pinning the JsonSchema.Net 7.0.0 API;
  - each fixture;
  - secret values never echoed;
  - a working directory different from the profile directory;
  - defaults and the full profile via `Get-ImportOption`;
  - no PnP call for an invalid profile;
  - the docs example equals `profiles/example.json`.
- **Docs and check:** `profiles/example.json`, `docs/profiles.md`,
  `build/Test-ImportProfiles.ps1` (a separate pwsh process), and a new check
  in `Invoke-Checks`.
- **Engine test:** the skeleton's test "never writes without -Execute,
  whatever the profile contains" is now two tests:
  - such a profile is rejected (`ProfileInvalid`), and nothing is written;
  - the options builder ignores `run.*` keys in a raw profile (the second
    safeguard).

### Findings from probes (pwsh 7.6.9)

- `Test-Json` reports only the first error. JsonSchema.Net 7.0.0 with
  `OutputFormat.List` returns every error.
- The raw messages contain values (`0 should be at least 1`), so messages
  are built from the keyword and the schema node instead.
- An `additionalProperties: false` error has an empty keyword, so it is
  recognized by the evaluation path.
- In list output, failing `anyOf` branches report errors even for a valid
  instance. The schema therefore avoids `anyOf`.
- `FromText` is used instead of `FromFile`, which registers the URI
  globally. A contract test re-imports the module to cover this.
- ICU accepts `de_DE`. The culture therefore has a schema pattern plus a
  `GetCultureInfo(name, predefinedOnly)` lookup.
- `[datetime]::ToString('%')` throws, which is the basis of the
  `dateFormats` check.

### Decisions within the spec (recorded in design.md implementation notes)

- Secret-like key names are matched after removing non-alphanumerics
  (`api_key`).
- A top-level `worksheet` gets a hint to use `source.worksheet`.
- Profiles are read as strict UTF-8.
- The code is in a dot-sourced `.ps1`, not `.psm1`; proposal and tasks were
  corrected.

### Checks

- `Invoke-Checks.ps1`: all pass (168 tests passed, 1 skipped as pending;
  profile check; lint; OpenSpec).
- Negative test: setting `batchSize` 0 in `profiles/example.json` made the
  profile check fail (exit 1). The file was restored byte for byte.

## 2026-12-09 (part 5): First three changes archived; living specs created

**Context:** the user merged PR #2 (`323a141`) and PR #3 (`3e99861`). The
local branches `feat/module-skeleton` and `feat/source-adapters` were
deleted. The work is on branch `chore/archive-v1-foundation`.

- **Archived** `add-module-skeleton-and-import-command`,
  `add-source-adapter-architecture` and `add-tabular-source-adapters`, in
  that order, to `openspec/changes/archive/2026-12-09-<name>/`. All
  artifacts were done and all tasks were complete (12/12, 10/10, 14/14).
- **Spec sync:** each delta had only ADDED requirements, and
  `openspec/specs/` was empty, so the sync created three new main specs:
  `import-command`, `source-adapters` and `tabular-sources`.
  - Each spec has the title `# <capability> Specification`, the delta's
    Purpose copied word for word, and the ADDED blocks under
    `## Requirements`.
  - Requirement and scenario counts match the deltas: 10/12, 12/14 and
    10/15.
  - The merge was done inline, following the archive skill. The CLI's
    deterministic merge is in maintenance mode.
- `docs/sources/tabular.md` and `docs/architecture/source-adapters.md` now
  link to the living specs instead of the change names. Provenance comments
  in the code keep the change names.
- **Checks:** `openspec validate --specs --strict`: 3/3 pass.
  `Invoke-Checks.ps1`: all pass (16 OpenSpec items: 13 active changes and 3
  specs).

---

## 2026-12-09 (part 4): PR #1 merged; skeleton, logging decisions, source adapters

**Context:** the user allowed `gh pr merge` (local permission rule in the
git-ignored `.claude/settings.local.json`), then asked for the next items and
said "go".

### Done

1. **PR #1 merged** (`eca8faa`), and the branch was deleted.
2. **`add-module-skeleton-and-import-command`** (branch
   `feat/module-skeleton`, PR #2, commit `32cd693`):
   - Manifest pins PnP.PowerShell 3.5.0 and ImportExcel 7.8.10 as
     `RequiredModules`. The module exports only `Import-SPListData`.
   - Parameter sets: `Url`, and `Connection` (a `PnPConnection` object).
   - Options precedence is defaults ← profile ← bound parameters, frozen
     read-only.
   - The engine runs the stages in order. Unimplemented stages throw
     `SPListImport.StageNotImplemented`.
   - Run-level errors are ErrorRecords with `SPListImport.<Name>` IDs.
   - PnP mocks are in `tests/Unit/TestHelpers/PnPMocks.psm1`.
3. **Logging and report formats explored** (commit `4411e5d`). The user
   chose:
   - "a": plain PowerShell streams, no PSFramework.
   - "on request": XLSX reports only when asked.
   - "xlsxreport": the switch is named `-XlsxReport` and replaces
     `-ReportFormat`.
   - JSON and CSV reports are always written.
4. **`add-source-adapter-architecture`** (branch `feat/source-adapters`,
   commit `9afb134`):
   - Record model, value normalization with read-issue codes, and the
     adapter registry.
   - Read stage and read statistics.
   - Contract: `docs/architecture/source-adapters.md`.
5. **`add-tabular-source-adapters`** (commit `d7beecf`, PR #3 stacked on PR
   #2):
   - XLSX: EPPlus on a read-only, shared FileStream.
   - CSV/TSV: a hand-written quote-aware parser.
   - Shared header handling.
   - 15 text fixtures and an XLSX fixture helper.
   - User docs: `docs/sources/tabular.md`.

### Design deviations found during implementation (design.md amended)

- **D1 (dates):** the design assumed EPPlus would return dates as `DateTime`.
  Probes showed that EPPlus 4.5.3.2 returns a saved and reopened date as a
  `double`.
  - Now: built-in number-format IDs 14-22, 27-36, 45-47 and 50-58, or custom
    formats containing `d`/`y`/`h`/`s` or a lone `m` outside quotes and
    brackets, are read as dates.
  - The value is converted with `FromOADate`. Workbooks using the 1904 date
    system get +1462 days.
  - `[h]:mm` elapsed-time formats stay numbers.
- **D2 (CSV parser):** `TextFieldParser` was rejected because it skips blank
  lines silently. Its `LineNumber` would then be wrong, and empty rows could
  not be counted.
- **D5 (fixtures):** EPPlus cannot write error cells, so the fixture helper
  patches `t="e"` into the sheet XML.
- **Spec reading:** extra CSV values cause the issue `read-extra-values` even
  when the extra values are empty (literal reading of the spec).

### Other fixes

- `Invoke-Checks.ps1` now prepends `.modules/` to `PSModulePath`.
- Pester mock bodies run in the test scope, so they use
  `$PesterBoundParameters` and `& (Get-Module SPListImport) { ... }`.
- `.gitattributes`:
  - `-text` for the BOM, UTF-16 and Windows-1252 fixtures.
  - `-whitespace` for fixtures whose whitespace is the test input
    (`git diff --check` flagged them).

### Checks

- `pwsh ./build/Invoke-Checks.ps1`: all pass (126 tests passed; 1 skipped,
  the pending end-to-end test).
- `openspec validate --strict` passes for all 16 changes.
- `git diff --check --cached`: clean.
- The negative test of the pin check was run once: it failed as expected,
  and the manifest was restored.

### Not done / open

- No integration tests yet (no test tenant). No changes were archived: the
  archive order is skeleton → architecture → tabular, after the PRs are
  merged.

---

## 2026-12-09 (part 3): Open decisions answered; V2/V3 swapped; PR

**Context:** after the four commits on `chore/project-conventions`, the user
asked for the open questions interactively (in German). They were asked in
three rounds of multiple choice.

### Answers (user decisions)

| Question | Answer |
|---|---|
| OpenSpec threshold in CONTRIBUTING.md | keep as written (now marked confirmed) |
| Auto-commit tooling | none (now marked confirmed) |
| Branch | push and open a PR against `main`; the user reviews and merges |
| V2/V3 order | **swapped: V2 = JSON, V3 = XML** (my literal reading "V2 XML, V3 JSON" was wrong) |
| `dryRun` in profiles | no; `-Execute` on the command line only |
| Auth settings in profiles | none, not even a client ID, tenant or thumbprint |
| Users not yet in the site | allowed in a real import and reported (`user-will-be-added`); never in a dry run |
| Date-time without offset | the site's regional time zone |
| Source values in reports | none by default (`-IncludeValuesInReport` opt-in); the failed-records CSV always has them |
| Authentication scope | `*.sharepoint.com` only, own app registration, no ACS secrets, no `-PersistLogin` |
| Umlauts in auto-mapping | fold to the base letter (`ü`→`u`); `ü`→`ue` only for fuzzy suggestions |
| Logging / report formats | **"we need to explore this"**: left open, TODO P0; noted in `add-import-reporting` design.md Open Questions |

### V2/V3 swap: what changed

- `add-json-source-adapter` is now V2. It is the first hierarchical source,
  sets the flat-field policy, introduces `recordPath` (dot-separated) and is
  the first producer of list values. Its prerequisite on the XML change was
  removed.
- `add-xml-source-adapter` is now V3. It adopts the JSON policy, reuses
  `recordPath` with slash syntax, and depends on `add-json-source-adapter`
  being archived.
- Ordering references were updated in `add-source-adapter-architecture`
  (proposal, design), the `add-import-profiles` design, AGENTS.md,
  `openspec/config.yaml`, HANDOFF and TODO. The specs themselves did not
  depend on the order, so no requirement text changed.

### Checks run

- `openspec validate --all --strict` and `build/Invoke-Checks.ps1`: see the
  HANDOFF entry for this part.

---

## 2026-12-09 (part 2): Scope widened, req-de.md turned into 16 OpenSpec changes, req-de.md deleted

**User requests (in German, translated):**

1. "The name should no longer be limited to Excel. We are conceptually
   building a generic structured-data-to-SharePoint-list importer", with a
   source-adapter abstraction that keeps sources and field converters strictly
   separate. The name SPListImport stays.
2. "V1 only Excel/CSV/TSV, then V2 and V3 XML and JSON. Open corresponding
   CRs." Interpreted as **V2 = XML, V3 = JSON** (literal order). **Corrected
   in part 3: V2 = JSON, V3 = XML.**
3. "Once all requirements from req-de.md have been absorbed into OpenSpec
   CRs, delete it."
4. "Yes" to creating the remaining CRs from req-de.md.

**Note:** the user typed `/opsx:explore` (the OpenSpec 1.x name). In 2.x the
skill is `/openspec-explore`. The skills only became loadable in the session
after `openspec init`.

### What was done

- Explore discussion (no files) about where the adapter/converter boundary
  lies. The key insight: format-specific decoding (Excel date serials,
  encodings, delimiters) belongs to adapters, so converters only see neutral
  values. Hierarchical sources (XML/JSON) need a record selector, and a nested
  field path syntax is deferred.
- Created 16 changes. They were written in this session (the 4 source changes)
  and by 4 parallel sub-agents (the 12 req-de.md changes), all from one shared
  decision brief. Every change has proposal, specs, design and tasks, and all
  pass `openspec validate --strict`.

  | Change | Capabilities | req-de.md |
  |---|---|---|
  | add-source-adapter-architecture | source-adapters | FR-01 (generalized), FR-09 locator, §4 `Sources/`, §10.2/3/7/8 |
  | add-tabular-source-adapters | tabular-sources | FR-01 (+TSV) |
  | add-xml-source-adapter (V2 → V3 in part 3) | xml-source | beyond req-de |
  | add-json-source-adapter (V3 → V2 in part 3) | json-source | beyond req-de |
  | add-sharepoint-connection-and-schema-discovery | sharepoint-connection, schema-discovery | FR-02, FR-03, FR-05 (unknown types) |
  | add-column-mapping | column-mapping | FR-04 1–3 |
  | add-mapping-assistance | mapping-assistance | FR-04 4, Phase 3 fuzzy/interactive/preview |
  | add-value-converters | value-conversion | FR-05 basic types, §5, §9 formats |
  | add-field-resolvers | field-resolvers | FR-05 User/Lookup/Taxonomy, §5.1 |
  | add-record-validation | record-validation | FR-06, §10.4, §10.6 |
  | add-module-skeleton-and-import-command | import-command | §4, §11 |
  | add-dry-run-and-import-execution | dry-run, import-execution | FR-07, FR-08, §7 last paragraph |
  | add-import-safety-guarantees | import-safety | §1.2, §7, §9 (existing items unchanged), §10.4–6 |
  | add-import-resume | import-resume | Phase 3 resume; performance design-only |
  | add-import-reporting | import-reporting | FR-09, §2.2 (PSFramework rejected) |
  | add-import-profiles | import-profiles | §6, Phase 3 JSON profiles |

- Probes with the pinned versions (scratch scripts, deleted) that grounded
  the designs:
  - EPPlus 4.5.3.2 (bundled with ImportExcel 7.8.10) returns `DateTime` for
    date-formatted cells.
  - `Import-Excel` drops row numbers and returns empty rows as all-null objects.
  - `Export-Excel` turns `"0042"` into 42 unless `-NoNumberConversion` is set.
  - `TextFieldParser` is available in pwsh 7.6.
  - `ConvertFrom-Json` turns ISO date strings into `DateTime`.
  - `JsonDocument` keeps duplicate keys and the exact digits of numbers.
  - Sub-agents found that `Test-Json` reports only the first error, while the
    bundled JsonSchema.Net 7.0.0 reports all errors with pointers.
- **Cross-change reconciliation.** Four inconsistencies were found after the
  sub-agents finished, and fixed:
  1. `column-mapping` design used an `Information` severity, but reporting
     defines only `Error`/`Warning`. Optional unmapped targets are now
     table rows, not issues.
  2. `duplicateCheckFields` (introduced by record-validation) was missing
     from the `import-profiles` spec and the design example. Added.
  3. `value-conversion` needs the site's regional time zone, but
     `schema-discovery` did not provide it. Added the requirement "Site
     regional time zone", plus the descriptor properties field-resolvers and
     value-conversion need (`RichText`, `ShowAsPercentage`, `Indexed`,
     `LookupWebId`, `AnchorId`).
  4. The `import-command` parameter table lacked the parameters other changes
     introduce (authentication, report, mapping assistance, resume,
     `-DuplicateCheckFields`, …). Added. `-ReportPath` was renamed to
     `-ReportDirectory` to match import-reporting.
- **req-de.md deleted** after a coverage check: each section and FR id
  is cited by at least one proposal. §2 and §8 are not spec material and live
  in AGENTS.md and TODO.md. Phase 4 (GUI) was only an optional idea, now in
  TODO "Later". References were updated in AGENTS.md, README.md,
  openspec/config.yaml (`context:` and proposal rule) and .gitattributes (the
  `-text` line was removed). AGENTS.md and config.yaml explain how to read the
  original: `git show 7337795:req-de.md`. Change proposals keep citing
  "req-de.md §x / FR-xx" as historical references.
- AGENTS.md: scope wording changed (structured data, V1/V2/V3),
  `src/Sources/` replaces `Readers/`, and `schemas/` was added as hand-authored.

### Decisions to review (made by this session or sub-agents, not confirmed by the user)

- Command: `Import-SPListData` (module `SPListImport`) replaces req-de §4
  `Import-List.ps1`. A real import needs `-Execute` plus confirmation.
  Profiles can never enable it: there is **no `dryRun` key**, a deviation from
  the req-de §6 example.
- Record statuses: `Empty`, `Invalid`, `Valid`, `Created`, `Failed`, `Unknown`.
  A batch with an undetermined outcome yields `Unknown`, never "failed".
- Profiles contain **no authentication settings at all** (no client ID or
  thumbprint). Secret-like key names are rejected. Profiles are versioned
  (`schemaVersion` 1) and come with a JSON Schema in `schemas/`.
- Authentication: SharePoint Online `*.sharepoint.com` only. Every login
  method needs an Entra ID app registration (client ID). No ACS client secrets
  and no `-PersistLogin`.
- Mapping: exact matches ignore case. Normalization folds diacritics
  (`ü`→`u`). Mapping targets must be internal names. Precedence is
  parameter > interactive > profile. A `null` mapping value ignores the source
  field.
- Users: a directory user not yet in the site is added during a real import
  (reported warning `user-will-be-added`). This is the one side effect beyond
  list items, and it never happens in a dry run.
- Date-times without an offset are interpreted in the **site's regional time
  zone**.
- Reports: JSON is canonical and mandatory. Records and issues CSVs are
  always written, XLSX on request. Reports contain no source values by default.
  The failed-records CSV *does* contain the original values, so they can be
  re-imported. Logging uses plain PowerShell streams, not PSFramework.
- CSV delimiter: comma or semicolon is detected from the header line, and an
  ambiguous line is an error. UTF-8 is strict by default.
- XML/JSON (V2/V3): flat records only. Nested content is skipped with a
  warning. `@attr` names XML attributes.

### Checks run

- `npx openspec validate --all --strict`: 16 passed, 0 failed (before and
  after the reconciliation edits).
- `build/Invoke-Checks.ps1`: see the HANDOFF entry for the final run.

### Open / deferred

- TODO P0: review the decisions above, confirm the OpenSpec threshold, commit,
  and answer the auto-commit question.
- Spikes: `Invoke-PnPBatch -Details` in PnP 3.5.0; JsonSchema.Net on pwsh 7.4.
- Committed afterwards (user said yes) on branch `chore/project-conventions`
  in four separate commits (dev env, generated output, spec, docs), plus this
  bookkeeping commit. Not pushed or merged.

---

## 2026-12-09: Project conventions and dev environment setup

**Goal (user request):** set up repository conventions before any project
content: an English-only language policy, a three-file persistent memory plus
a close-out checklist, a spec-driven change workflow, an AI context file, a
feature-branch workflow, the generated vs. source distinction, a reproducible
dev environment, and an optional Repowise suggestion.

**Starting state:** `main` with two commits (`Initial commit`: LICENSE MIT
and README; `Add files via upload`: `req-de.md`, the German requirements
v0.1 with CRLF line endings, uploaded via the GitHub web UI).

### Decisions

- **Stack:** PowerShell 7 + PnP.PowerShell + ImportExcel + Pester, as
  `req-de.md` §2 specifies. The user was not asked because the requirements
  already decide it. The C#/.NET port (§2.3) is noted as a future option only.
- **Context file:** `AGENTS.md` is canonical because it is read by many AI
  tools. `CLAUDE.md` imports it with `@AGENTS.md`. `openspec/config.yaml`
  `context:` repeats the essentials, because OpenSpec injects it into every
  artifact. Rejected: CLAUDE.md as the sole file (tool-specific), and
  duplicating everything in three places (they would drift). The rule is that
  AGENTS.md wins any conflict.
- **Language policy exception:** `req-de.md` stays in German as a preserved
  source quotation. It is not translated in place. English requirements will
  live in `openspec/specs/`. Whether to move it to `docs/source/` is open (TODO P0).
- **OpenSpec 2.3.0**, pinned exactly in `package.json` (no caret) with
  `package-lock.json`. It was the latest at setup (published 2026-12-02).
  Initialized with `openspec init --tools claude --scope project --no-copilot-cloud --language English`.
  `--scope project` is required: since 2.1.0, skills install globally
  (`~/.agents/skills`) by default, and that would not travel with the repo.
  Result: skills in `.agents/skills/`, symlinked from `.claude/skills/`.
  Both are treated as generated (`npx openspec update`). The core profile
  gives propose/explore/apply/update/sync/archive. Six more workflows
  (new, continue, ff, bulk-archive, verify, onboard) are available through
  `openspec config profile`; not enabled.
  - 2.x notes relevant to future bumps: 2.0 replaced the `/opsx:*` command
    files with skills. 2.1.1 makes `validate --strict` warn on a MODIFIED
    requirement that grows past 500 characters. 2.3.0 adds lifecycle hooks and
    puts deterministic spec merging in archive into maintenance mode. 1.x had
    already made `--strict` fail on missing WHEN/THEN and on requirements over 500 characters.
  - Side effect: `openspec init` registers the project in the user-level
    `~/.local/share/openspec/projects.json` (outside the repo).
- **Dev environment:** a Nix flake (the user's machine has Nix) pins pwsh and
  Node through `flake.lock` (nixpkgs `f13cc2263db2`, 2026-12-06, giving
  PowerShell 7.6.9 and Node 22.23.5; OpenSpec needs Node ≥ 22.20).
  PowerShell modules are pinned separately in `build/dependencies.psd1` and
  installed with `Save-PSResource` into the repo-local `.modules/`
  (git-ignored). Why separate: SharePoint admins are often on Windows without
  Nix, and nixpkgs does not package PSGallery modules. Rejected: a
  devcontainer (heavier, and interactive PnP auth from a container is
  awkward); installing modules into the user scope (not isolated or reproducible).
- **Module pins** (latest on PSGallery on 2026-12-09): PnP.PowerShell 3.5.0,
  ImportExcel 7.8.10, Pester 6.3.0, PSScriptAnalyzer 1.25.0. PSFramework
  (optional in req-de.md §2.2) is **not** pinned yet; the decision is deferred (TODO P1).
- **Verification script:** `build/Invoke-Checks.ps1` runs the module-pin
  check, PSScriptAnalyzer, Pester unit tests (skipped while none exist),
  `openspec validate --all --strict` and `git diff --check HEAD`.
  Integration tests are deliberately excluded because they need a tenant.
- **OpenSpec threshold:** a proposed line is written in CONTRIBUTING.md
  (behavior, formats, public interface, safety, architecture → spec; docs,
  examples, fixtures, tests for specified behavior, behavior-preserving
  fixes and refactors → TODO only). **This still needs the user's confirmation.**
- **Branch prefixes:** feat, fix, refactor, test, docs, content (examples,
  sample profiles, fixtures), chore. Commit types add `spec:`.
- **Repowise:** evaluated as the user asked, and not set up. Its
  LANGUAGE_SUPPORT.md lists no PowerShell (`.ps1`/`.psm1`) support in any tier.
  Only language-agnostic git-history features (hotspots, co-change) would
  work. It may become relevant if a C# port happens (C# is "Full" tier). Only
  local CLI/MCP use would ever be in scope; it would be advisory and never a gate.
- **`.gitattributes`:** LF for text files, with `req-de.md` marked `-text`
  so its original CRLF bytes are preserved and never show as modified.

### Checks run

- `nix develop path:. -c pwsh --version` → 7.6.9; `node --version` → v22.23.5.
- `build/Install-Dependencies.ps1` installed all four modules into `.modules/`.
- `build/Invoke-Checks.ps1` passes: modules present, PSScriptAnalyzer clean on
  `build/`, unit tests skipped (none yet), OpenSpec "No items found to
  validate" (exit 0), no whitespace errors.
- First run of Invoke-Checks reported a false failure: the
  `Install-Dependencies.ps1 -Check` success path did not set an exit code, and
  command output leaked into the check's return value. Fixed with an explicit
  `exit 0` and by piping tool output to `Out-Host`.

### Open / deferred

See TODO.md § P0. Everything is **uncommitted on `main`**. The user is to
review it and decide on branch and commits.
