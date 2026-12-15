# AGENTS.md — SPListImport project context

This is the canonical context file for every AI assistant and every human
working in this repository. `CLAUDE.md` imports it, and
`openspec/config.yaml` (`context:`) repeats its essentials. If they ever
disagree, **this file wins**: fix the others.

## Mandatory session protocol

1. **Start every session by reading [`docs/HANDOFF.md`](docs/HANDOFF.md).**
   No session remembers the last one. The repository is the only memory
   (`docs/HANDOFF.md`, `docs/SESSION_LOG.md`, `TODO.md`, `openspec/`).
2. **End every session by following [`docs/SESSION_CLOSE.md`](docs/SESSION_CLOSE.md).**
   That means verifying the work, checking the diff, removing scratch files, and
   then updating `TODO.md` → `docs/SESSION_LOG.md` → `docs/HANDOFF.md`, in that order.

## Language policy

All repository content must be in **English**, whatever language the
conversation is in. This covers code, identifiers, comments, docs, specs,
OpenSpec artifacts, commit messages, branch names, config, test names, log
and error messages.
The only exception is a **direct quotation of a source**, which may keep its
non-English original. Mark it as a quotation and give an English rendering
next to it where it matters.

The original German requirements document `req-de.md` (v0.1) was **deleted on
2026-12-09** after every requirement in it had been turned into an OpenSpec
change (user decision). Change proposals still cite it as "req-de.md §x / FR-xx".
To read the original, run `git show 7337795:req-de.md`.

## Domain summary

SPListImport is an open-source tool (MIT) for importing structured tabular
data into **existing SharePoint Online lists**: XLSX, CSV and TSV in V1,
JSON in V2, XML in V3 ("structured data to SharePoint lists"). Its core
principle is a **schema-driven import**. The target list's field schema
(read via PnP.PowerShell) decides how each source value is mapped,
converted and validated. There is no hard-coded field mapping.

Pipeline stages, each a separate module that can be tested on its own:
**read** (source adapters → neutral record model) → **schema discovery** (list fields, writability) →
**mapping** (InternalName → DisplayName → normalized → optional fuzzy with
confirmation) → **conversion** (one converter/resolver per SharePoint
`TypeAsString`) → **validation** → **write** (`Add-PnPListItem` /
`Set-PnPListItem`, batched) →
**report** (CSV/XLSX/JSON).

Non-negotiable safety guarantees (from req-de.md §7 and §10, now `import-safety`):

- **Writes limited to the write mode.** `insert` (the default) only creates
  items; `update` and `upsert` change existing items matched by key fields,
  only in mapped fields with values. No delete of items, ever, and no list
  schema changes. (V1 was insert-only; the user rewrote this convention on
  2026-12-13, change `add-upsert`, because no productive installation
  existed.)
- **Dry run is the default.** A real import needs explicit confirmation.
- **Validation first.** Nothing is written for a record that failed validation.
- Each record's outcome is traceable (source row → item ID or error). A
  failed batch is never reported as wholly failed without checking which items
  were actually created.
- No secrets (passwords, tokens, client secrets) in import profiles, logs,
  reports or the repository. Avoid needless personal data in error logs.
- Integration tests must prove that existing list items are left unchanged
  (and, for update/upsert, that only the matched items change).

Non-goals: document libraries, attachments, sync/delete, version history,
full migration tooling.

Requirements: the living, English, validated requirements are the specs in
`openspec/specs/` (filled as changes are archived) and, until then, the
delta specs of the active changes in `openspec/changes/`.

## Tech stack and why

| Component | Version pin | Why |
|---|---|---|
| PowerShell | 7.6.x via `flake.lock` (code targets ≥ 7.4.6, enforced by the manifest) | Native host for PnP.PowerShell; admins already script SharePoint in it |
| PnP.PowerShell | 3.5.0 | Mature SharePoint Online cmdlets for schema, users, items, batching |
| ImportExcel | 7.8.10 | Reads/writes XLSX without Excel installed |
| Pester | 6.3.0 | Unit/integration tests; converters are tested in isolation |
| PSScriptAnalyzer | 1.25.0 | Lint |
| OpenSpec CLI | 2.3.0 (`package.json`, exact) | Spec-driven change workflow (dev tooling only) |
| Node.js | 22.x via `flake.lock` (≥ 22.20 required by OpenSpec) | Only to run OpenSpec |
| Nix flake | `flake.lock` | Reproducible dev shell on Linux/macOS |

PowerShell module pins are in `build/dependencies.psd1` and are installed
into the repo-local `.modules/` directory, which works with or without Nix.
A later C#/.NET port is possible (req-de.md §2.3, historical). Keep data models and
import-profile formats implementation-independent (for example JSON Schema,
not PowerShell-specific types). Never host PnP.PowerShell from C#.

## Repository structure

Layout (entries marked "(planned)" do not exist yet):

```text
AGENTS.md                 canonical AI/human context (this file)
CLAUDE.md                 Claude Code entry point → imports AGENTS.md
CONTRIBUTING.md           branch/commit workflow, verification checklist
TODO.md                   prioritized backlog + Done log
README.md                 user-facing overview
docs/
  HANDOFF.md              read first: orientation + "Current State" log
  SESSION_LOG.md          full-detail chronological session log
  SESSION_CLOSE.md        end-of-session checklist
  architecture/           how the parts fit (e.g. source-adapters.md)
  sources/, profiles.md, sharepoint-connection.md, mapping.md, conversion.md,
                          resolvers.md, validation.md, import-execution.md,
                          reports.md, resume.md, safety.md, export.md   user docs
openspec/
  config.yaml             OpenSpec project config (context + rules)
  specs/                  living specs (source of truth for behavior)
  changes/                active change proposals; archive/ = completed
build/
  dependencies.psd1       pinned PowerShell module versions
  Install-Dependencies.ps1  installs pins into .modules/
  Invoke-Checks.ps1       default verification checklist
  Test-ImportProfiles.ps1 validates profiles/ and profile fixtures (run by Invoke-Checks)
  Measure-Import.ps1      local performance benchmark with fake PnP (never run by Invoke-Checks)
src/                      module SPListImport: SPListImport.psd1/.psm1 (exports
                          Import-SPListData and Export-SPListData); internal .ps1 files dot-sourced
                          from Core/ (engine, options, profile), Sources/ (source
                          adapters + registry; replaces req-de.md's Readers/),
                          Converters/ (converter registry), SharePoint/ (connection,
                          schema discovery, *.psd1 data), Reporting/, Export/
                          (list export: fields, items, value formatters, file writers)
tests/Unit/               Pester unit tests, no SharePoint access; PnP mocks in
                          tests/Unit/TestHelpers/
tests/Fixtures/           test inputs (tabular sources, profiles valid/invalid)
tests/Integration/        opt-in Pester tests against a dedicated test list (env vars;
                          see tests/Integration/README.md; never run by Invoke-Checks)
profiles/                 example import profiles (no secrets; validated by Invoke-Checks)
schemas/                  JSON Schemas, e.g. import-profile.schema.json (hand-authored)
examples/                 (planned) sample input files
.github/workflows/checks.yml  CI: build/Invoke-Checks.ps1 in the Nix dev shell on PRs/pushes to main,
                          plus unit tests on the oldest supported pwsh (7.4.6)
flake.nix / flake.lock    Nix dev shell
package.json / package-lock.json  OpenSpec CLI pin
PSScriptAnalyzerSettings.psd1  lint config
```

### Hand-authored vs. generated (never hand-edit generated files)

| Path | Kind | Regenerate with |
|---|---|---|
| `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, `TODO.md`, `README.md`, `docs/**` | hand-authored | — |
| `flake.nix`, `package.json`, `build/**`, `.github/**`, `PSScriptAnalyzerSettings.psd1`, `.gitignore`, `.gitattributes` | hand-authored | — |
| `openspec/config.yaml`, `schemas/**`, `profiles/**` | hand-authored | — |
| `openspec/changes/<name>/**` (active) | authored via the OpenSpec workflow (propose/apply) | — |
| `openspec/specs/**` | **workflow-maintained**: change only through a change's delta specs plus sync/archive, never edited directly | `/openspec-sync-specs`, `/openspec-archive-change` |
| `openspec/changes/archive/**` | **frozen history**: never edit | written by archive |
| `flake.lock` | generated | `nix flake update` (deliberate bump) |
| `package-lock.json` | generated | `npm install` after editing `package.json` |
| `.agents/skills/**`, `.claude/skills/*` (symlinks) | generated by OpenSpec | `npx openspec update` |
| `node_modules/` | generated, git-ignored | `npm ci` |
| `.modules/` | generated, git-ignored | `pwsh ./build/Install-Dependencies.ps1` |
| import reports / logs (future, e.g. `reports/`) | generated, git-ignored | produced by import runs |

If you find a generated file that has to change, change its source and
regenerate it. When a generator's output changes as a side effect, commit it
separately (`chore: regenerate …`).

## Working rules

- Non-trivial structural or pipeline changes go through **OpenSpec**
  (propose → apply → archive). The exact threshold is in
  `CONTRIBUTING.md` § "When is an OpenSpec change required?". Content and
  curation work stays in `TODO.md`.
- Branching, commit style and the "done" checklist: `CONTRIBUTING.md`.
- Dev environment: `nix develop`, then `npm ci && pwsh ./build/Install-Dependencies.ps1`.
  Verification: `pwsh ./build/Invoke-Checks.ps1`.
- Never put tenant URLs, credentials, real user e-mails or real list data in
  the repository. Use `contoso.sharepoint.com` and fictional data in examples
  and tests.
- Optional tooling that is *not* adopted: Repowise does not support PowerShell
  (checked 2026-12-09). See `docs/SESSION_LOG.md`.
