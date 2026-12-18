# TODO — SPListImport backlog

Prioritized: P0 = next up, P1 = soon, P2 = later. Each item says whether
it needs an OpenSpec change (`[spec]`) or not (`[todo-only]`). See
`CONTRIBUTING.md` § "When is an OpenSpec change required?".

Finished items move to `## Done` and are never deleted. Record enough
detail (root cause, numbers, what was tried and rejected) that nobody has to
work it out again.

## P0: open decisions (2026-12-09)

None open.

## P1: V1 implementation

- [ ] **Implement the V1 changes in dependency order.** Archive each change
      before any change that depends on it is archived (see each tasks.md).
      Suggested order:
      1. ~~skeleton~~, ~~source adapter architecture~~, ~~tabular
         adapters~~: archived 2026-12-09 (see Done). Stage functions after the
         read stage are still stubs that throw `SPListImport.StageNotImplemented`;
         each stage change replaces its stub. `tests/Unit/EndToEnd.Tests.ps1`
         is skipped until all V1 stages exist.
      3. ~~`add-import-profiles`~~: archived 2026-12-09 (see Done).
      4. `add-sharepoint-connection-and-schema-discovery`: implemented on
         `feat/sharepoint-schema-discovery` except task 3.1 (the integration
         test is written but has not run: needs the test tenant). Archive
         after it has run.
      5. ~~`add-column-mapping`~~: archived 2026-12-10 (see Done).
      6. ~~`add-value-converters`~~: archived 2026-12-10 (see Done).
         `add-field-resolvers`: implemented on `feat/field-resolvers` except
         tasks 2.5, 3.3 and 4.3 (integration tests written, not run: need the
         test tenant). Archive after they have run, like step 4.
         `add-record-validation`: implemented on `feat/record-validation`
         except task 4.4 (integration test written, not run). Archive after
         it has run.
      7. `add-dry-run-and-import-execution`: implemented on
         `feat/import-execution` except task 1.1 (tenant spike) and 5.1
         (integration test written, not run). Archive after both have run.
         `add-import-reporting`: implemented on `feat/import-reporting`
         (13/13 tasks; no tenant needed). Archive it once
         `add-dry-run-and-import-execution` is archived (its dry-run spec was
         reworded here too).
      8. `add-import-safety-guarantees`: implemented on `feat/import-safety`
         except task 5.1 (snapshot integration test written, not run). Archive
         after it has run. **All V1 changes are implemented**; what is left for
         V1 is the tenant run and the archives (next item).
      `[spec]`
- [ ] **Run the opt-in integration tests against the test tenant**
      (`tests/Integration/`, see its README): `SchemaDiscovery.Tests.ps1`
      (schema discovery task 3.1) and `FieldResolvers.Tests.ps1` (field
      resolvers tasks 2.5, 3.3, 4.3; needs `SPLISTIMPORT_IT_USER` and
      `SPLISTIMPORT_IT_TERM`) and `RecordValidation.Tests.ps1` (record
      validation task 4.4; needs the unique field `ItCode`) and
      `ImportExecution.Tests.ps1` (import execution task 5.1; **adds items**
      to the test list) and `ImportSafety.Tests.ps1` (import safety task 5.1;
      **adds 20 items**; the list needs existing items) and
      `ItemUpdate.Tests.ps1` (upsert task 5.1 of `add-upsert`; **adds 6
      items and updates 2 of them**). Then archive the
      changes in dependency order: schema discovery, field resolvers, record
      validation, import execution + import reporting, import safety.
      `[todo-only]`
- [ ] **Spike (tenant part):** does `Invoke-PnPBatch -Details` `ResponseJson`
      contain the new item's `Id` in PnP.PowerShell 3.5.0? This is task 1.1 of
      `add-dry-run-and-import-execution` and needs the integration test list.
      The offline part is done (see Done). The writer already handles both
      answers (no ID → `Unknown`); record the captured output in
      `docs/SESSION_LOG.md`. `[todo-only]`
- [ ] **Integration test environment** (needs the user): a dedicated
      SharePoint Online test site, the test list described in
      `tests/Integration/README.md` (built by
      `tests/Integration/Initialize-TestList.ps1`, which needs a term set),
      and an app registration (credentials kept outside the repo). The first run closes task 3.1 of
      `add-sharepoint-connection-and-schema-discovery` and also checks, against
      a real tenant:
      - `Get-PnPWeb -Includes RegionalSettings.TimeZone`;
      - `Get-PnPList -Includes EffectiveBasePermissions`;
      - the SchemaXml attribute names;
      - the time zone table entry of the test site.
      `[todo-only]`

## P2: later versions

- [ ] **Performance (only if needed):** the benchmark baseline (2026-12-11,
      `build/Measure-Import.ps1`) is 220 records/s locally. Conversion takes
      46% and reading 16%. SharePoint writes are slower than that, so there
      is no need yet. Levers if a real import shows one: see
      `add-import-resume` design D6. `[todo-only]`
- [ ] **Apply the four proposed changes** (proposed 2026-12-12, user
      decisions in SESSION_LOG part 27). Suggested order, smallest first;
      each is independent unless noted: `[spec]`
      1. ~~`add-txt-as-tsv-default`~~: archived 2026-12-12 (see Done).
      2. ~~`add-suggestion-threshold-option`~~: archived 2026-12-12 (see Done).
      3. ~~`add-profile-connection-settings`~~: archived 2026-12-12 (see Done).
      4. ~~`add-report-retention`~~: implemented 2026-12-12 (see Done).
         Archive only after the PR is merged **and** `add-import-reporting`
         is archived (that one waits for the tenant).
- [ ] **Archive `add-national-cloud-support`** (implemented 2026-12-13, see
      Done) only after `add-sharepoint-connection-and-schema-discovery` is
      archived (its delta modifies "SharePoint Online only"; that change
      waits for the tenant). `[spec]`
- [ ] **Archive `add-upsert`** (implemented 2026-12-13, see Done) only
      after `add-import-safety-guarantees`, `add-dry-run-and-import-execution`,
      `add-record-validation`, `add-import-reporting` and `add-import-resume`
      are archived (its deltas modify their requirements), and after
      `tests/Integration/ItemUpdate.Tests.ps1` has run against the tenant
      (task 5.1). `[spec]`
- [ ] **Archive `add-edit-permission-check`** (implemented 2026-12-13, see
      Done) only after `add-sharepoint-connection-and-schema-discovery` (the
      main spec `sharepoint-connection` exists only then) and `add-upsert`
      are archived. `[spec]`
- [ ] **Archive `add-import-result-details`** (implemented 2026-12-15,
      see Done; all 5 tasks done, no tenant test needed). Archive after
      `add-upsert` (both change the `import-command` result requirement).
      `[spec]`
- [ ] **Apply `add-gui`** (proposed 2026-12-14, see Done) after
      `add-import-result-details` is merged. Task 1.1 is a spike on
      **Windows** (worker runspace, interactive sign-in, progress), and task
      5.2 is a manual checklist on Windows against the test list. Both need
      the user's Windows machine. Archive after `add-import-result-details`
      and after the manual checklist has run. `[spec]`
- [ ] **Archive `add-user-display-name-resolution`** (implemented
      2026-12-14, see Done; all tasks except 4.1, whose integration test is
      written but has not run: it needs the test tenant). Archive after
      `add-field-resolvers` and after 4.1 has run. `[spec]`
- [ ] **Archive `add-sharepoint-export-values`** (implemented 2026-12-14,
      see Done; all 8 tasks done, no tenant test needed). Archive after
      `add-field-resolvers`, whose delta defines the lookup behavior that
      this change's lookup notation builds on. `[spec]`
- [ ] **Archive `add-list-export`** (implemented 2026-12-15, see Done;
      all tasks except 4.4, whose integration test
      `tests/Integration/ListExport.Tests.ps1` is written but has not run:
      it needs the test tenant). Archive after 4.4 has run. The change is
      independent of the other open changes (new capability `list-export`;
      it only adds a permission purpose to schema discovery). `[spec]`
- [ ] **Apply `add-list-creation`** (proposed 2026-12-17, see Done; CR
      of the user: create a missing target list, with type discovery from
      the source). 16 tasks in 6 groups; no tenant needed except 6.1.
      Archive only after `add-import-safety-guarantees` and `add-upsert`
      (its `import-safety` delta modifies their requirements). `[spec]`
- [ ] **Later (no CR yet):** `[spec]`
      - REST/JSON endpoint source, SQL query source

## Done

- [x] **2026-12-17: Proposed `add-list-creation`** (`[spec]`; branch
      `spec/propose-list-creation`). New capabilities `source-type-discovery`
      (offline, strict inference over neutral records, converters as the fit
      test) and `list-creation` (JSON list definition with a shipped schema,
      `New-SPListDefinition`, `Import-SPListData -CreateList
      [-ListDefinition]`, planned schema in the dry run, creation after
      confirmation, read-back check, no delete on partial failure). Deltas:
      `import-safety` (one allowed schema operation: create a missing list)
      and `import-command` (list creation in the stage order). Details in
      SESSION_LOG part 51.
- [x] **2026-12-15: Implemented `add-list-export`** (`[spec]`; branch
      `feat/list-export`). New public command `Export-SPListData` (manifest
      exports two commands now) in `src/SPListImport.psm1`, pipeline in the
      new folder `src/Export/`: `ExportCommand.ps1` (format from extension
      or `-Format`, path checks incl. missing directory and `-Force`,
      options via `Get-ImportOption` with the connection parameters only,
      `Invoke-ExportEngine`), `ExportFields.ps1` (default = writable and
      supported fields; `-Fields` by internal name exact, then
      case-insensitive, then display name; ambiguous display names stop;
      headers fall back to the internal name), `ExportItems.ps1`
      (`Get-PnPListItem -PageSize 2000`, view via `Get-PnPView` + CAML
      `RecursiveAll`, `LinkTitle*` → `Title`, folders skipped),
      `ValueFormatters.ps1` (registry by `TypeAsString`; people: e-mail,
      site user e-mail/login, group title, else display name with
      `export-person-unresolved`; terms via `Get-ImportTermSetTerm` with its
      fallbacks; dates with the offset only for an ambiguous local time;
      rich text flattened) and `ExportFiles.ps1` (temp file + `File.Move`).
      `Get-ImportTargetSchema -Purpose Export` checks only
      `ViewListItems` (`ListAccessDenied`) and skips the field overview.
      Spec delta corrected: XLSX dates are text cells (design D10 had it
      right, the requirement said date cells). Pitfalls found: PowerShell
      variable names are case-insensitive, so `foreach ($column in
      $Column)` overwrote the parameter (only the last column survived
      from row 2 on); a command mocked twice (Register-PnPMock, then the
      test) gets no bound parameters in the second mock; a `ListPipeBind`
      has no public ID; `ConvertFrom-Json` turns ISO strings into
      DateTime, so the tests read JSON with System.Text.Json like the
      importer. Tests: `tests/Unit/Export/ListExport.Tests.ps1` (37) and
      `ExportRoundTrip.Tests.ps1` (9: CSV, XLSX and JSON re-imported as a
      dry run, all values equal, write cmdlets throw). 1158 unit tests pass.

- [x] **2026-12-15: Proposed `add-list-export`** (`[spec]`). User decisions:
      purpose round trip (export → edit → import without loss), formats
      CSV/XLSX/JSON (XML later), selection by `-Fields` and `-View` (no free
      CAML). New capability `list-export`; a separate command and pipeline,
      reusing connection, schema discovery and the term tree reader.
      Rejected: `Import-SPListData -Direction Export` (no shared
      parameters, the import's safety defaults make no sense for a read).

- [x] **2026-12-15: Implemented `add-import-result-details`** (`[spec]`;
      branch `feat/import-result-details`). `-IncludeDetails` (option path
      `run.includeDetails`, command line only; a profile with
      `options.includeDetails` is rejected as an unknown key) adds
      `Mapping` (all mapping rows incl. unmapped sources and unfed writable
      targets, with `Origin`), `MappingIssues`, `TargetFields` (writable
      schema fields: InternalName, DisplayName, Type, Required) and
      `Records` (`$context.Output.Records`) to the result, built by
      `Get-ImportResultDetail` in `ImportEngine.ps1`. Without the switch the
      properties are absent. Report unchanged (no values without
      `-IncludeValuesInReport`). 7 tests in
      `tests/Unit/Core/ResultDetails.Tests.ps1` plus one invalid profile
      fixture.

- [x] **2026-12-14: Implemented `add-sharepoint-export-values`** (`[spec]`;
      branch `feat/sharepoint-export-values`). `options.sharePointExportValues`
      / `-SharePointExportValues` (default off). `ConvertFrom-ImportExportNotation`
      turns a Lookup/LookupMulti string of `Label;#ID` pairs (≥ 2 parts, even
      count, every second part `^\d+$`, empty parts from a leading/trailing
      `;#` dropped) into the list of labels; it runs in both conversion paths
      (`ConvertTo-ImportFieldValue` and `Initialize-ImportResolution`), so the
      resolver cache is keyed by the labels (one SharePoint query for 100
      records with `Beta;#17`). The existing shared rules then give one item
      for Lookup, `multiple-values-not-allowed` for several pairs on a single
      Lookup, and the items for LookupMulti. `Get-ImportValueItem` splits at
      `;#` instead of the delimiter when the option is on and the string
      contains it. `ConvertTo-TextFieldValue` trims Text strings
      (`String.Trim()`) with the warning `text-trimmed` (message without the
      value), then checks line breaks on the trimmed text. Settings read the
      flag with `Get-ObjectPropertyValue` (StrictMode-safe for settings built
      without it). 25 new unit tests; Pester 1089 passed.

- [x] **2026-12-14: Proposed `add-sharepoint-export-values`** (`[spec]`)
      after the tenant dry run (lookup values in `Label;#ID` notation, `;#`
      between multi-value items, edge line breaks in single-line text, all
      from a SharePoint Excel export). User decision: its own change and its
      own option. Out of scope: mapping source lookup IDs, `Label|GUID` and
      `ID;#Name` notations, trimming Note fields.

- [x] **2026-12-14: Implemented `add-user-display-name-resolution`**
      (`[spec]`; branch `feat/user-display-names`). `options.resolveUserDisplayNames`
      / `-ResolveUserDisplayNames` (default off). With it, a person value that
      is no identifier and no allowed site group is matched by exact display
      name in the site users (persons only, `SiteUsersByTitle` from the same
      `Get-PnPUser` pass) and in the directory (people picker, users only,
      exact `DisplayText`); the union by account must hold exactly one
      person. Resolutions carry `MatchedBy = 'DisplayName'`; the conversion
      stage counts values and distinct names; the report gets
      `displayNameMatches` (schema updated) and a note, without names. The
      `user-identifier-invalid` message names the option. Integration test
      written (not run). Docs: resolvers, profiles, reports, README (also a
      troubleshooting row for "The required module 'PnP.PowerShell' is not
      loaded", seen on the user's machine with PnP.PowerShell 3.1.0
      installed). Pester 1037 → 1064.

- [x] **2026-12-14: Check dependencies when the module script is imported
      directly** (`[todo-only]`, bug fix; branch `fix/load-without-manifest`).
      The user imported `src/SPListImport.psm1` instead of the manifest, so
      PowerShell skipped `RequiredModules` and `PowerShellVersion`; reading
      `.xlsx` then failed with "Unable to find type
      [OfficeOpenXml.ExcelPackage]", which the new XLSX diagnosis (PR #50)
      misreported as an unreadable package. Now `Assert-ImportModuleDependency`
      (called from the `.psm1`) repeats the version check and loads the pinned
      modules (no-op after a manifest import), or stops with
      `DependencyMissing` / `DependencyVersionConflict` /
      `PowerShellVersionNotSupported`. The XLSX reader checks for the EPPlus
      type first (`DependencyMissing`). README: import the manifest, new
      troubleshooting rows. Pester 1030 → 1037 (one test imports the `.psm1`
      in a child pwsh).

- [x] **2026-12-14: Proposed `add-user-display-name-resolution`**
      (`[spec]`) after the tenant dry run (about 1,300 person values per field
      were display names from a SharePoint Excel export). User decisions:
      opt-in (option `resolveUserDisplayNames`, switch
      `-ResolveUserDisplayNames`); look up in site users **and** the tenant
      directory (people picker, exact `DisplayText` only). Own calls: the
      directory is asked even after a unique site match (namesakes elsewhere
      → `user-ambiguous`; rejected: site-only shortcut); group names keep
      winning; no fuzzy matching or reordering of names; the report notes
      counts only.

- [x] **2026-12-14: Explain why an `.xlsx` cannot be read** (`[todo-only]`;
      branch `fix/xlsx-unreadable-diagnostics`). Two `.xlsx` files from the
      user's SharePoint Excel export failed with only "cannot be read as an
      XLSX workbook". `SourceUnreadable` now adds the reason from the file's
      first bytes: an encrypted workbook (OLE compound file with an
      `EncryptedPackage` stream: password, sensitivity label or rights
      management), an Excel 97-2003 `.xls`, an HTML/XML file (for example a
      saved web query), or a damaged or Strict Open XML package (with the
      EPPlus exception). `-Verbose` logs the full exception. An empty file is
      already `WorksheetNotFound` (EPPlus opens it as a new workbook). Pester
      1025 → 1030.
- [x] **2026-12-14: Term loading confirmed on the tenant** (PR #49). The
      user's rerun read 16 terms at depth 1 and the dry run completed:
      1355 records, 1341 invalid. Analysis of the issues file (5856 issues):
      person fields with display names (~1300 each, the SharePoint export
      writes display names), dates in a non-ISO format (culture was
      `invariant`), lookup values not found (434), line breaks in a
      single-line field (249), unknown terms (177), and choice values outside
      the field's choices (116). Advice given: use the `.xlsx` (typed dates)
      or `-Culture de-DE`. Open: resolving display names (a possible change,
      waiting for the user's decision).

- [x] **2026-12-14: Read managed metadata terms level by level with CSOM**
      (`[todo-only]`, bug fix; branch `fix/term-tree-loading`). The user's
      `-Verbose` rerun with PR #48 confirmed: the term set and its group are
      found by ID, but `Get-PnPTerm -IncludeChildTerms -IncludeDeprecated`
      fails server-side with "Specified argument was out of the range of valid
      values. Parameter name: index" (not a permission error: the term store
      was readable). Now `Read-ImportTermSetTree` reads the tree by term set
      ID with CSOM, one level per round (terms, then labels, chunks of 200),
      without a term group; `Get-PnPTerm` in the term group is only the
      fallback, and the error names every failed step. Found while testing
      with CSOM fakes: the pipeline unrolled the term collections (an
      unloaded CSOM collection throws when enumerated); lists are used now.
      Pester 1022 → 1025. Not yet confirmed on the tenant.

- [x] **2026-12-14: Fixed the term set lookup for managed metadata fields**
      (`[todo-only]`, bug fix; branch `fix/term-set-lookup`). First run
      against a real tenant (user, Windows): the dry run stopped with
      `TermSetUnavailable` "Specified argument was out of the range of valid
      values. Parameter name: index" (a server-side .NET Framework message).
      Cause, not yet confirmed: the lookup loaded `Get-PnPTermGroup
      -Includes TermSets` for **all** term groups, so one unreadable group
      stopped the run. Now: (1) direct CSOM lookup `TermStore.GetTermSet(id)`
      and its group; (2) fallback: list the groups and read each group's term
      sets with `Get-PnPTermSet`, skipping unreadable groups; (3) the error
      names the term store and term set IDs and every failed step (exception
      type and message, category `ReadError` vs `ObjectNotFound`), and
      `-Verbose` logs each step with the full exception. 7 new unit tests;
      Pester 1015 → 1022. The direct CSOM path is mocked in unit tests and has
      to be confirmed by the user's rerun (`-Verbose`).

- [x] **2026-12-14: Proposed `add-import-result-details` and `add-gui`**
      (`[spec]`) after an explore session on the Phase 4 GUI. User decisions:
      audience is admins who already use PowerShell, and power users;
      Windows only (WPF); typical imports are a few thousand rows and recur;
      the GUI is a profile editor plus dry-run viewer with a full dry run per
      check, not a staged engine API (rejected for now: large architecture
      change, and 5-15 s per check is acceptable at these sizes). Rejected:
      Terminal.Gui/`Out-ConsoleGridView` as the GUI (cross-platform not
      needed); WinForms (WPF DataGrid binds PSObjects and marks cells).
      `add-import-result-details` is the engine groundwork (switch named
      `-IncludeDetails`, not `-PassThru`: the cmdlet already returns a
      result, and the details include mapping and target fields, not only
      records).

- [x] **2026-12-13: Implemented `add-edit-permission-check`** (5/5 tasks,
      no tenant needed). `Test-ImportAddPermission` became
      `Test-ImportListPermission -Permission AddListItems|EditListItems`;
      the schema stage checks add for `insert`/`upsert` and edit for
      `update`/`upsert` (`SPListImport.EditPermissionMissing`, dry run
      warns); target schema has `CanEditItems` (`$null` in `insert`). The
      PnP mock defaults now include `EditListItems` (Contribute level), so
      the existing update/upsert tests keep running. 7 new unit tests; Pester
      1008 → 1015. No integration test (needs a restricted second identity).

- [x] **2026-12-13: Proposed `add-edit-permission-check`** (`[spec]`). The
      user chose it over the tenant step and a new source. Delta for
      `sharepoint-connection`: "Add permission checked before writing"
      modified (only for `insert`/`upsert`), new "Edit permission checked
      before writing" (`SPListImport.EditPermissionMissing`). Design D1-D4
      (check per write mode at the schema stage; `upsert` always needs both
      permissions; rejected: a data-dependent check after validation).

- [x] **2026-12-13: Implemented `add-upsert`** (17/17 tasks; task 5.1's
      integration test is written but not run: needs the tenant). New
      `src/Core/WriteMode.ps1` (write mode and key field checks, matching
      records to items with one query on the first key field, type-aware
      change detection) and `src/Reporting/UpdatesFile.ps1`
      (`<runId>.updates.csv`). `-WriteMode`/`-KeyFields` and profile
      `options.writeMode`/`options.keyFields`; statuses `Updated` and
      `Unchanged`; report `reportVersion` 2 (`action`, `changedFields`,
      counts `updated`/`unchanged`, `resume.skippedUpdated`); resume keeps the
      earlier run's write mode. `Set-PnPListItem -UpdateType Update` with
      only the changed fields; an update can never clear a field. Deviation
      from the proposal: the updates file is `<runId>.updates.csv` (not
      `<runId>-updates.csv`) so report retention removes it with its run.
      Not done: the *Edit Items* permission is not checked in advance
      (documented; SharePoint rejects the update and the record is `Failed`).
      Safety convention reworded in AGENTS.md, config.yaml, CONTRIBUTING,
      README and docs/safety.md. Unit tests 962 → 1008.

- [x] **2026-12-13: Proposed `add-upsert`** (`[spec]`, interactive with
      the user). New capability `item-update`; deltas for `import-safety`
      ("Insert only" renamed and rewritten as "Writes limited to the write
      mode"), `import-execution`, `dry-run`, `record-validation`,
      `import-reporting`, `import-resume`, `import-command` and
      `import-profiles`. Design D1-D8, 17 tasks.

- [x] **2026-12-13: Integration test list setup script** (test tooling,
      `[todo-only]`). `tests/Integration/Initialize-TestList.ps1` creates the
      lookup target list (Alpha, Beta), the test list with the 17 `It*`
      fields of the README table (field XML; taxonomy via
      `Add-PnPTaxonomyField -TermSetPath`), and an `ItCode` seed item. Adds
      only what is missing, reports `Created`/`Exists`/`Mismatch`/`WhatIf`,
      refuses a non-list with the same title, needs a PnP connection.
      `tests/Unit/IntegrationSetup.Tests.ps1` (7 tests, mocked PnP) checks
      the field set against the README table, the field settings, a second
      run, a type mismatch, `-WhatIf`, a library, and no connection. Not
      yet run against a tenant.
- [x] **2026-12-13: Implemented `add-national-cloud-support`** (4/4 tasks,
      no tenant needed). New `src/SharePoint/Clouds.psd1` (host suffix →
      PnP `AzureEnvironment` and display name) and `Get-SharePointCloud`;
      `Test-SharePointOnlineUrl` is based on it, and the `SiteNotSupported`
      message lists the supported host forms from the table.
      `Connect-ImportTarget` passes `-AzureEnvironment` only for national
      clouds and names the cloud in the verbose sign-in line. Tests (+24):
      host mapping, look-alike and `sharepoint.de` rejection, message,
      3 clouds × 4 sign-in methods, no environment for worldwide, passed
      and current national-cloud connections. Docs:
      `docs/sharepoint-connection.md#national-clouds`, README.
- [x] **2026-12-13: Proposed `add-national-cloud-support`** (4/4
      artifacts, `openspec validate --strict` passes). Hosts → cloud table
      in a new `src/SharePoint/Clouds.psd1` (D1), no new parameter (D2),
      `-AzureEnvironment` only outside `Production` (D3), existing
      connections used as they are (D4). Out of scope: `sharepoint.de`
      (retired), BleuCloud/DelosCloud/GovSGCloud, Custom. Endpoint names
      checked against PnP.Framework 3.5.0 strings.
- [x] **2026-12-12: Implemented `add-report-retention`** (5/5 tasks, no
      tenant needed). `-ReportRetentionDays` / `-ReportRetentionRuns`
      (`ValidateScript` ≥ 1, message "at least 1") and
      `options.reportRetentionDays` / `options.reportRetentionRuns`
      (schema minimum 1); both recorded in the report's options. New
      `src/Reporting/ReportRetention.ps1`: `Get-ImportReportRun` (D1 pattern,
      start time from the ID), `Select-ImportReportRetention` (D2-D4),
      `Invoke-ImportReportRetention` (called at the end of
      `Write-ImportReport`, also for aborted runs whose report was written;
      never throws). `Test-ImportReportRemoval`: `$Cmdlet.ShouldProcess`
      only with `-WhatIf` or an explicitly bound `-Confirm` (D5), otherwise
      no prompt. Summary line tagged `ReportRetention` (D6). Docs:
      `docs/reports.md#removing-old-reports-retention`, `docs/profiles.md`,
      README.

- [x] **2026-12-12: Archived `add-profile-connection-settings`**
      (`import-profiles` +5 ~3 →1 renamed, `mapping-assistance` ~1).

- [x] **2026-12-12: Implemented `add-profile-connection-settings`** (8/8
      tasks, no tenant needed). Profile `schemaVersion` 1 or 2; version 2
      may contain `connection` (`clientId` GUID, `tenant`,
      `certificateThumbprint` 40 hex, `certificatePath`, `deviceLogin`), at
      most one sign-in method. Schema gate `if schemaVersion 1 then
      connection: false` (failing `if` branches are filtered out of the
      schema errors). Secret rule exempts exactly
      `/connection/certificateThumbprint` and `/connection/certificatePath`.
      Options: profile `connection.*` merges per key; a truthy sign-in method
      parameter clears the profile's method, `-Connection` clears all
      profile sign-in values. Relative `certificatePath` resolves against
      the profile directory. `-SaveProfile` writes version 2 + `connection`
      only when sign-in settings are set, never the password. New example
      `profiles/example-unattended.json`. Docs: `docs/profiles.md`,
      `docs/sharepoint-connection.md`, `docs/mapping.md`, README.

- [x] **2026-12-12: Archived `add-suggestion-threshold-option`**
      (`import-profiles` +1, `mapping-assistance` +1).

- [x] **2026-12-12: Implemented `add-suggestion-threshold-option`** (4/4
      tasks, no tenant needed). `-SuggestionThreshold` /
      `options.suggestionThreshold`, whole percent 50-100, default 75,
      compared with the rounded score as displayed (D1). Out-of-range values
      fail before connecting (parameter message names "from 50 to 100";
      profile schema min/max). The threshold is in the report's
      `options.options`. Code `Get-ImportMappingSuggestion -Threshold` in
      `src/Core/MappingAssistance.ps1`; docs `docs/mapping.md#suggestions`.

- [x] **2026-12-12: Implemented `add-txt-as-tsv-default`** (4/4 tasks, no
      tenant needed). `.txt` is registered for the `tsv` adapter. A `.txt`
      file whose format comes from the extension, without `-Delimiter`,
      fails with `SPListImport.TextFileNotTabDelimited` when its header line
      has `,` or `;` but no tab (before connecting). Code
      `src/Sources/SourceRegistry.ps1`, `Assert-TextFileTabDelimited` in
      `src/Sources/CsvSource.ps1`; docs `docs/sources/tabular.md#txt-files`.
      Archived on 2026-12-12 to
      `openspec/changes/archive/2026-12-12-add-txt-as-tsv-default/` (main spec
      `tabular-sources` updated: +1, ~1).

- [x] **2026-12-11: Implemented `add-nested-field-paths`** (11/11 tasks, no
      tenant needed). JSON objects and XML elements below a record become
      path fields at any depth (`owner.mail`, `owner.address.city`,
      `owner.@id`, `amount.@currency`), one dot syntax for both formats,
      matched and mapped like any field (`owner.mail` → `ownermail` matches
      `Owner Mail`). Still skipped and reported: JSON arrays of objects,
      XML repeated nested elements and mixed content. A record that skips a
      path where others deliver a field gets `read-value-nested` (D5); a
      literal `owner.mail` next to the path owner > mail stops the read with
      `DuplicateFieldName` (D4). Shared helpers in
      `src/Sources/SourceRecord.ps1`, walks in `JsonSource.ps1` and
      `XmlSource.ps1`. Benchmark `Measure-Import.ps1 -Nested`: 170 records/s
      against 175 for flat JSON (SESSION_LOG part 25). Archived on
      2026-12-12 to `openspec/changes/archive/2026-12-12-add-nested-field-paths/`
      (main specs `json-source`, `xml-source`, `source-adapters` updated).
- [x] **2026-12-11: Implemented `add-xml-source-adapter`** (V3, 10/10
      tasks, no tenant needed). `.xml` files are streamed with a secure
      `XmlReader` (DOCTYPE refused: no XXE, no entity expansion). The root's
      child elements, or the elements at `-RecordPath
      export/projects/project`, are the records; text-only children and
      attributes (`@id`) are fields, repeated elements are lists, nested
      elements are skipped and reported like JSON. Locators
      `projects.xml, record 5, line 88`. Code `src/Sources/XmlSource.ps1`,
      decisions in design D6, docs `docs/sources/xml.md`. Archived on
      2026-12-11 to `openspec/changes/archive/2026-12-11-add-xml-source-adapter/`
      (new main spec `openspec/specs/xml-source/spec.md`).
- [x] **2026-12-11: Implemented `add-json-source-adapter`** (V2, 10/10
      tasks, no tenant needed). `.json` files are read with
      `System.Text.Json` (no date inference, exact decimals, duplicate keys
      visible). The root array, or the array at `-RecordPath export.projects`,
      holds the records; arrays of scalars become lists; nested content is
      skipped with a `source-nested-skipped` warning and listed in the report
      (`source.skippedNested`). Locators are JSON paths
      (`$.export.projects[4]`). Code `src/Sources/JsonSource.ps1`, decisions
      in design D6, docs `docs/sources/json.md`. Archived on 2026-12-11 to
      `openspec/changes/archive/2026-12-11-add-json-source-adapter/` (new
      main spec `openspec/specs/json-source/spec.md`).
- [x] **2026-12-11: No "What if:" noise from internal steps.** The last
      four `ForEach-Object <Member>` calls (validation, failed records,
      schema discovery, XLSX worksheets) use the script block form, so a
      `-WhatIf` run no longer prints "Retrieve the value for property"
      lines. Guard: `tests/Unit/Safety/WhatIfOutput.Tests.ps1` scans `src`
      with the PowerShell AST.
- [x] **2026-12-11: Implemented `add-mapping-assistance`** (13/13 tasks, no
      tenant needed). Unmapped, ambiguous and conflicting source columns get
      up to three similar-name suggestions (Levenshtein on two name forms,
      umlaut transliteration, threshold 0.75); a dry run reports them as
      `mapping-suggestion` warnings and in the report (`mappingSuggestions`).
      `-InteractiveMapping` asks per column (stops with
      `InteractiveHostRequired` in a non-interactive session before
      reading), `-Preview`/`-PreviewCount` shows converted records before
      any confirmation, `-SaveProfile` writes the confirmed mapping as a
      profile. The reserved-parameter table is now empty. Code in
      `src/Core/MappingAssistance.ps1`, decisions in design D6, docs in
      `docs/mapping.md` § Mapping assistance. Archived on 2026-12-11 to
      `openspec/changes/archive/2026-12-11-add-mapping-assistance/` (new
      main spec `openspec/specs/mapping-assistance/spec.md`).

- [x] **2026-12-11: Implemented `add-import-resume`** (11/12 tasks; 5.2,
      the integration test, is written but needs the test tenant).
      `-ResumeFrom <report>` processes only the records the earlier report
      does not mark `Created`, and `Unknown` records only with
      `-IncludeUnknown`. It refuses a changed source (SHA-256), a different
      site or list, or changed source options before reading or connecting.
      Failed-records files are recognized by their first four columns and
      re-import cleanly. `build/Measure-Import.ps1` is the benchmark.
      Decisions settled during implementation: design D7. Archive after the
      integration test (`tests/Integration/ImportResume.Tests.ps1`) has run.
- [x] **2026-12-11: Implemented `raise-minimum-powershell-version`** (8/8
      tasks, no tenant needed). The manifest requires PowerShell 7.4.6
      (`#Requires` can't express a patch level, so those lines stay at 7.4
      with a comment); `build/Invoke-Checks.ps1` stops early on older pwsh;
      README/CONTRIBUTING/AGENTS updated. Archived on 2026-12-11 to
      `openspec/changes/archive/2026-12-11-raise-minimum-powershell-version/`.
- [x] **2026-12-11: Implemented `reject-unimplemented-parameters`** (6/6
      tasks, no tenant needed). `-InteractiveMapping`, `-Preview`,
      `-SaveProfile`, `-ResumeFrom`, `-IncludeUnknown` now stop the run with
      `SPListImport.ParameterNotImplemented` before the profile or source is
      read (a switch set to `$false` is allowed). Table in
      `src/Core/ReservedParameters.ps1`; help marker kept in step by a test;
      `add-mapping-assistance` (4.3) and `add-import-resume` (2.6) take their
      parameters off the table. Archived on 2026-12-11 to
      `openspec/changes/archive/2026-12-11-reject-unimplemented-parameters/`
      (two requirements synced into `openspec/specs/import-command`).
- [x] **2026-12-11: User guide in the README** (user request). Install
      steps that work (the old quick start lacked the module install and
      `-ClientId`), app registration summary, first import step by step,
      common tasks, statuses and report files, troubleshooting table,
      limitations, links to the reference docs.
- [x] **2026-12-11: Spike: JsonSchema.Net on pwsh 7.4.** Bundled versions,
      read from PowerShell's `Microsoft.PowerShell.Commands.Utility.csproj` at
      each release tag: 7.4.0 → 5.2.6; 7.4.1-7.4.5 → 5.2.7; 7.4.6-7.4.22 →
      7.0.4; 7.6.0-7.6.9 → 7.4.0 (the dev shell's DLL reports assembly
      version 7.0.0.0, which earlier notes called "7.0.0"). New CI job
      `oldest-pwsh` installs a checksum-verified pwsh 7.4.6 and runs the unit
      tests and the profile check: 617/617 pass, all fixtures as expected.
      Follow-up: raise the minimum to 7.4.6 (P1).
- [x] **2026-12-10: CI.** `.github/workflows/checks.yml` runs
      `build/Invoke-Checks.ps1` in the Nix dev shell (`nix develop`) on pull
      requests to `main`, pushes to `main` and manual dispatch. Actions are
      pinned to commit SHAs; `.modules/` and the npm cache are cached, keyed
      on `build/dependencies.psd1`, `package-lock.json` and `flake.lock`.
      Integration tests are never run in CI. Documented in `AGENTS.md` and
      `CONTRIBUTING.md`.
- [x] **2026-12-10: Implemented `add-import-safety-guarantees`** (10/11
      tasks; the snapshot integration test needs the tenant).
      - Most guarantees existed; added: architecture test (AST scan of `src/`
        for changing PnP cmdlets, per-file allow-list), existing item count in
        the confirmation when duplicate detection is off, `execute` profile
        key and `accessKey`/`privateKey` secret keys rejected, "attachments
        are not supported" in the mapping messages, `usersAdded` in the
        report, `docs/safety.md` (linked from README).
      - `tests/Unit/Safety/ImportSafety.Tests.ps1` (25): decline/confirm via
        a test `ICommandRuntime`, 1000 records with an invalid last one, no
        source values in any stream or report file.
      - Fixed: `-WhatIf` reached `New-Item`/`Remove-Item` in reporting, so
        no report directory was created.
      - Library scenario reworded (the run reads the source before the list).

- [x] **2026-12-10: Implemented `add-import-reporting`** (13/13 tasks).
      - Report for every run that started reading, also aborted ones:
        `<runId>.report.json` (schema `schemas/import-report.schema.json`,
        `reportVersion` 1), `.records.csv`, `.issues.csv`, `.report.xlsx`
        with `-XlsxReport`; run ID `yyyyMMddTHHmmssZ-xxxx`, files never
        overwritten. Journal (`.journal.jsonl`) for real imports; leftover
        journals become Aborted reports on the next run.
      - Privacy: no values unless `-IncludeValuesInReport` (then issue
        `sourceValue`, and dry-run values on Verbose); options allowlist, no
        connection settings.
      - Specs reworded (flagged in the PR): the failed-records file is the
        report's failed CSV (`<runId>.failed.csv`) and keeps source values;
        dry-run converted values only with the opt-in.
      - `tests/Unit/EndToEnd.Tests.ps1` runs (no longer skipped); unit tests
        write their reports to TestDrive (`PSDefaultParameterValues`).
        592 tests pass. Docs: `docs/reports.md`.

- [x] **2026-12-10: Implemented `add-dry-run-and-import-execution`** (10/12
      tasks; the tenant spike 1.1 and the integration test 5.1 need the
      tenant).
      - `src/SharePoint/WriteStage.ps1` replaces the stub: only Valid
        records, only `Add-PnPListItem`, chunks of `batchSize` (1–1000,
        checked before connecting) through `New-PnPBatch` /
        `Invoke-PnPBatch -Details`, `batchSize` 1 without a batch. Outcomes
        Created (with `ItemId`) / Failed (`write-failed`) / Unknown
        (`write-outcome-unknown`, never retried). `continueOnError = false`
        stops after the first chunk with a problem.
      - `src/Reporting/FailedRecords.ps1`: `failed-records-<stamp>.csv`
        (UTF-8 BOM, original values, never overwrites) and
        `FailedRecordsPath` in the result. `src/Reporting/RunOutput.ps1`:
        `Context.Output` and the dry-run summary.
      - Found: `ConvertFrom-Json` rejects SharePoint's item JSON (duplicate
        `Id`/`ID` keys); the writer uses `System.Text.Json`.
      - Tests: `tests/Unit/SharePoint/ImportExecution.Tests.ps1` (25),
        `tests/Unit/DryRun.Tests.ps1` (3; every write cmdlet throws);
        560 unit tests pass. Docs: `docs/import-execution.md`.

- [x] **2026-12-10: Implemented `add-record-validation`** (8/9 tasks; the
      integration test needs the tenant).
      - `src/Core/ValidationStage.ps1` replaces the stub: import-level checks
        (run errors `MappedFieldNotWritable`, `RequiredFieldUnmapped`,
        `DuplicateCheckFieldInvalid`), required values, text length, number
        range, unique values in the source and against the list (CAML `<In>`,
        500 per query), opt-in `possible-duplicate` with
        `duplicateCheckFields`, and the statuses Empty/Valid/Invalid.
      - Spec reworded: a dry run with an unmapped required field gives every
        record `required-value-missing` instead of stopping (column-mapping
        lets dry runs continue).
      - `duplicateCheckFields` was already in the profile schema; nothing to add.
      - 33 tests in `tests/Unit/Core/RecordValidation.Tests.ps1`;
        `docs/validation.md`; `tests/Integration/RecordValidation.Tests.ps1`.

- [x] **2026-12-10: Implemented `add-field-resolvers`** (12/15 tasks; the
      three integration tests are written but need the tenant).
      - Resolvers for User/UserMulti, Lookup/LookupMulti and
        TaxonomyFieldType/TaxonomyFieldTypeMulti, registered in the converter
        registry with `-RequiresConnection -Resolver`.
      - Two-phase resolution with a per-run cache (`ResolverCache.ps1`):
        one bulk call per field for the distinct values, misses cached.
      - Users: e-mail/UPN/claims only, site users then the people picker
        (exact matches only), groups in people-and-groups fields, selection
        group check, `user-will-be-added`; `Complete-ImportUserResolution`
        adds them only in a real import, before the first write.
      - Lookups: `lookupKeyFields` or the display field; prefetch up to 5,000
        items, CAML `<In>` batches above; run errors for unusable key fields.
      - Taxonomy: term set via its term group, anchor subtree, labels, paths,
        GUIDs; ambiguous, deprecated, not-available errors; never creates terms.
      - 78 tests in `tests/Unit/Converters/FieldResolvers.Tests.ps1`;
        `docs/resolvers.md`; `tests/Integration/FieldResolvers.Tests.ps1`.

- [x] **2026-12-10: Archived `add-value-converters`** after PR #10 was merged
      (`7a95cc6`). New main spec `openspec/specs/value-conversion/`
      (20 requirements, 32 scenarios). The requirement "Unsupported field
      types" was reworded before the sync: column mapping stops the run, and
      `unsupported-field-type` is the conversion-stage safety net. Archive:
      `openspec/changes/archive/2026-12-10-add-value-converters/`.

- [x] **2026-12-10: Implemented `add-value-converters`** (12/12 tasks;
      archive after merge).
      - Converter registry with built-in converters for Text, Note, Number,
        Integer, Currency, Boolean, DateTime, Choice, MultiChoice and URL;
        resolvers will register with `-RequiresConnection`.
      - Shared rules in `ConvertTo-ImportFieldValue` (null = omit, single vs.
        multi value, delimiter splitting, duplicates).
      - Strict culture-aware numbers (group check), 15-digit precision
        warning, fixed boolean words, date parsing order, site wall-clock
        time with DST checks, date-only fields, choice canonicalization, URL
        format.
      - The stage stores `Record.Values`; record issues gained an optional
        `Value`. 137 tests in `tests/Unit/Converters/ValueConversion.Tests.ps1`;
        `docs/conversion.md`.

- [x] **2026-12-10: Archived `add-column-mapping`** after PR #8 was merged
      (`f95c642`). New main spec `openspec/specs/column-mapping/`
      (9 requirements, 17 scenarios). Archive:
      `openspec/changes/archive/2026-12-10-add-column-mapping/`.

- [x] **2026-12-09: Implemented `add-column-mapping`** (11/11 tasks;
      archive after merge).
      - `src/Core/MappingEngine.ps1`: normalization (`_xHHHH_` decoding,
        diacritic folding, `ß` → `ss`, letters and digits), the three
        automatic stages over writable and supported fields, ambiguity and
        conflict detection (warnings, columns left out), manual mappings to
        internal names only, duplicate-target and coverage checks.
      - `src/Core/MappingStage.ps1`: the dry-run mapping table (information
        stream, tag `FieldMapping`); `SPListImport.MappingInvalid` stops every
        run on invalid manual mappings before conversion;
        `SPListImport.MappingIncomplete` stops a real import on coverage errors.
      - The read stage stores `Context.SourceFields`; the options record
        `run.mappingOrigin` (profile or parameter).
      - 45 new tests in `tests/Unit/Core/ColumnMapping.Tests.ps1` (including a
        determinism test with shuffled descriptors); `docs/mapping.md`.

- [x] **2026-12-09: Implemented `add-sharepoint-connection-and-schema-discovery`**
      (13/14 tasks; 3.1 waits for a test tenant).
      - Connection resolution: passed connection → current connection →
        session cache → new sign-in (interactive, device code, certificate
        thumbprint or file). Never `-PersistLogin`.
      - Plain field descriptors from SchemaXml, exclusion rules, a minimal
        converter registry, and the field overview in the dry run.
      - Add-permission check; read-only cmdlets only.
      - Site time zone via a mapping table (SharePoint has no Windows ID),
        with an offset check and an IANA alias fallback.
      - `docs/sharepoint-connection.md`. Details in the design.md
        implementation notes.

- [x] **2026-12-09: Archived `add-import-profiles`** after PR #5 was merged
      (`2d739aa`). New main spec `openspec/specs/import-profiles/`
      (11 requirements). Archive:
      `openspec/changes/archive/2026-12-09-add-import-profiles/`.

- [x] **2026-12-09: Implemented `add-import-profiles`** (10/10 tasks;
      archive after merge).
      - `schemas/import-profile.schema.json` and a two-layer validator in
        `src/Core/ImportProfile.ps1`: JsonSchema.Net list output plus rules
        for secrets, dryRun, schemaVersion, culture and date formats.
      - All errors are reported at once with JSON pointers and without
        values.
      - `profiles/example.json`, `docs/profiles.md`, and the check
        `build/Test-ImportProfiles.ps1` in `Invoke-Checks`.
      - Implementation notes are in design.md: FromText instead of
        FromFile, no `anyOf`, value-free messages.

- [x] **2026-12-09: Archived the first three V1 changes** after PR #2 and
      PR #3 were merged (`323a141`, `3e99861`). Each created a new main spec:
      - `add-module-skeleton-and-import-command`:
        `openspec/specs/import-command/`;
        `openspec/changes/archive/2026-12-09-add-module-skeleton-and-import-command/`.
      - `add-source-adapter-architecture`: `openspec/specs/source-adapters/`;
        `openspec/changes/archive/2026-12-09-add-source-adapter-architecture/`.
      - `add-tabular-source-adapters`: `openspec/specs/tabular-sources/`;
        `openspec/changes/archive/2026-12-09-add-tabular-source-adapters/`.

- [x] **2026-12-09: Implemented the source adapters** (PR #3, stacked on
      PR #2). `add-source-adapter-architecture` (commit `9afb134`) and
      `add-tabular-source-adapters` (commit `d7beecf`). Implementation
      findings that changed the design:
      - EPPlus 4.5.3.2 reloads saved dates as `double`, so dates are detected
        by number format.
      - `TextFieldParser` skips blank lines, which breaks line locators. It
        was replaced by a quote-aware line parser.
      - EPPlus cannot write error cells, so fixtures patch the sheet XML.
      Details: SESSION_LOG part 4.

- [x] **2026-12-09: Implemented `add-module-skeleton-and-import-command`**
      (PR #2, commits `32cd693`, `4411e5d`; not yet archived).

- [x] **2026-12-09: Explored logging and report formats** (with the user).
      Decisions: plain PowerShell streams, no PSFramework (D6 of
      `add-import-reporting`); every run writes the JSON report (canonical,
      used by resume) and the CSVs; XLSX only on request via the new switch
      `-XlsxReport`, which replaces `-ReportFormat <string[]>` (D6a). Captured
      in `add-import-reporting` (design, spec wording, proposal) and
      `add-module-skeleton-and-import-command` (design D3, code on PR #2).

- [x] **2026-12-09: Merged `chore/project-conventions` into `main`** (PR #1,
      merge commit `eca8faa`); branch deleted locally and on GitHub.

- [x] **2026-12-09: Offline spike on `Invoke-PnPBatch`.** Results are in the
      `add-dry-run-and-import-execution` design (Context): `-Details` returns
      one `{HttpStatusCode, ResponseJson}` per request in queue order (order
      verified in the PnP Core source). Errors are output objects
      (`BatchResult`), not exceptions. By default the batch continues after a
      failure. PnP splits at 100 requests per HTTP `$batch`. Still open: is the
      item `Id` in `ResponseJson` (needs a tenant).

- [x] **2026-12-09: Open decisions answered by the user** (interactive Q&A):
      OpenSpec threshold as written in CONTRIBUTING.md; no auto-commit tooling;
      push the branch and open a PR; **V2 = JSON, V3 = XML** (swapped in all
      changes and docs); no `dryRun` in profiles (`-Execute` only); no
      authentication settings in profiles; users not yet in the site are added
      during a real import and reported; date-times without an offset use the
      site's time zone; reports contain no source values by default, while the
      failed-records CSV does; `*.sharepoint.com` only, own app registration,
      no ACS secrets, no `-PersistLogin`; diacritic folding (`ü`→`u`) for
      automatic mapping, `ü`→`ue` only in fuzzy suggestions. Logging and report
      formats: open, to be explored (P0).

- [x] **2026-12-09: Work committed on `chore/project-conventions`.** Four
      commits: `chore:` dev environment + OpenSpec setup, `chore:` generated
      skills + package-lock, `spec:` 16 changes + req-de.md removal, `docs:`
      context/workflow/memory files. Not pushed.

- [x] **2026-12-09: All of req-de.md turned into OpenSpec changes; req-de.md deleted.**
      There are 16 changes in `openspec/changes/`. Four are source adapters
      (architecture and tabular for V1, JSON for V2, XML for V3). Twelve come
      from req-de.md: connection/schema, column-mapping, mapping-assistance,
      value-converters, field-resolvers, record-validation,
      module/import-command, dry-run/execution, import-safety, import-resume,
      import-reporting and import-profiles. Coverage check: every req-de.md
      section and FR id is cited by at least one proposal. §2 (stack) lives in
      AGENTS.md and §8 (phases) here. §8 Phase 4 (GUI) was only an optional
      idea and is listed under "Later". Four cross-change inconsistencies were
      fixed; see SESSION_LOG. User decision: delete req-de.md once fully
      covered. The original can be read with `git show 7337795:req-de.md`.
- [x] **2026-12-09: Scope widened from Excel to structured data.** V1 covers
      XLSX/CSV/TSV, V2 JSON, V3 XML (user decision; first read as V2 XML / V3 JSON,
      then corrected by the user the same day). The name SPListImport
      stays. A source-adapter abstraction with a neutral record model keeps
      source formats and SharePoint field converters strictly separate.
- [x] **2026-12-09: Project conventions and dev environment set up.**
      Added AGENTS.md (canonical context) and CLAUDE.md (imports it); the
      memory files (docs/HANDOFF.md, docs/SESSION_LOG.md, TODO.md) and the
      docs/SESSION_CLOSE.md checklist; CONTRIBUTING.md; OpenSpec 2.3.0 pinned
      in package.json and initialized with `--tools claude --scope project`;
      a Nix flake (nixpkgs f13cc22, 2026-12-06 → pwsh 7.6.9, Node 22.23.5);
      PS module pins in build/dependencies.psd1 (PnP.PowerShell 3.5.0,
      ImportExcel 7.8.10, Pester 6.3.0, PSScriptAnalyzer 1.25.0) installed
      into .modules/. `build/Invoke-Checks.ps1` passes. Repowise was evaluated
      and not adopted, because it has no PowerShell support. Details in
      SESSION_LOG.md.
