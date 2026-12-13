# Contributing to SPListImport

Read `AGENTS.md` first. It covers the project context, the language policy
(everything in English) and the generated vs. hand-authored file table.

## Dev environment

```bash
nix develop                              # pinned pwsh + Node (flake.lock)
npm ci                                   # pinned OpenSpec CLI (package-lock.json)
pwsh ./build/Install-Dependencies.ps1    # pinned PS modules → .modules/
pwsh ./build/Invoke-Checks.ps1           # default verification
```

Without Nix (Windows/macOS): install PowerShell ≥ 7.4.6 and Node ≥ 22.20, run
the same three commands, then put the modules on your path:
`$env:PSModulePath = "$PWD/.modules$([IO.Path]::PathSeparator)$env:PSModulePath"`.

## Branching

- `main` is the integration branch. It must always be reproducible and
  validated: `build/Invoke-Checks.ps1` passes on every commit on `main`.
- There are **no** permanent `develop`, `release/*` or `hotfix/*` branches.
- Work happens on short-lived branches named for their purpose:

  | Prefix | Use for |
  |---|---|
  | `feat/<name>` | new behavior (usually backed by an OpenSpec change with the same `<name>`) |
  | `fix/<name>` | bug fixes |
  | `refactor/<name>` | changes that leave behavior as is |
  | `test/<name>` | tests only |
  | `docs/<topic>` | documentation |
  | `content/<topic>` | example files, sample import profiles, test fixtures |
  | `chore/<topic>` | tooling, dependency pins, CI, generator output |

- Each branch has one primary change. Small supporting fixes may ride along,
  and the commit message names them.
- Delete the branch after merging. Tag meaningful states (`v0.1.0`, …)
  instead of keeping release branches. Tags follow SemVer.
- Fetch before branching. Commits can also reach `origin/main` from the
  GitHub web UI (the "Add files via upload" commit, for example).

## Commits

[Conventional Commits](https://www.conventionalcommits.org/):
`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `content:`, `chore:`,
`spec:` (OpenSpec proposal/spec-only commits). Scope is optional, e.g.
`feat(converters): add Currency converter`.

- Keep implementation, unrelated content and accidental generator output
  (lockfiles, `.agents/skills/`) in **separate commits**.
- Messages are in English (see the language policy).
- Never commit secrets, tenant URLs, real user data, `.modules/`,
  `node_modules/` or import reports.

### Auto-commits

No tool in this repository auto-commits (confirmed by the user on 2026-12-09). If you turn on
an IDE feature or extension that auto-commits (autosave commits, AI
agents that commit for you), **record it here**. Either way, a clean
`git status` does not prove that nothing changed. Before a handoff, check
`git log` and `git diff <last-known-commit>..HEAD`, not only the status.

## When is an OpenSpec change required?

The line for this project (confirmed by the user on 2026-12-09):

**Needs an OpenSpec change** (`/openspec-propose` → `/openspec-apply-change` → `/openspec-archive-change`):

- new or changed behavior in any pipeline stage (read, schema discovery,
  mapping, conversion, validation, write, report)
- a new SharePoint field type converter or resolver
- the format of import profiles, reports or logs (anything a user or a
  future C# port depends on)
- public command or parameter names, parameter defaults, exit codes
- anything touching the safety guarantees (writes limited to the write mode,
  dry-run default, confirmation, validation-first, secret handling)
- architecture: module layout, new runtime dependency, major-version
  dependency bump, runtime/platform support

**Stays in `TODO.md` only** (no proposal):

- docs and README prose, examples, sample profiles that match the existing
  format, test fixtures
- new tests for behavior that is already specified
- bug fixes that restore specified behavior (if the spec is ambiguous, fix
  the spec through a change)
- refactoring that leaves behavior as is; lint and formatting
- patch/minor dependency bumps and dev-tooling tweaks (record them in
  `SESSION_LOG.md`)

If in doubt, write the proposal. It's cheap.

## Definition of done: verification checklist

Run `pwsh ./build/Invoke-Checks.ps1`. It covers:

1. **Pinned modules present**: `build/Install-Dependencies.ps1 -Check`
2. **Lint**: PSScriptAnalyzer over `src/` and `build/`
3. **Unit tests**: Pester over `tests/Unit` (no SharePoint access, PnP cmdlets mocked)
4. **Spec validation**: `npx openspec validate --all --strict`
5. **Whitespace**: `git diff --check HEAD`. It only sees tracked files, so
   stage new files (`git add -N`) before running it.

CI (`.github/workflows/checks.yml`) runs the same script in the Nix dev shell
on every pull request to `main` and every push to `main`. A red check blocks
nothing by itself, but do not merge a PR whose check fails. CI never runs the
integration tests. A second job (`oldest-pwsh`) runs the unit tests and the
profile check on the oldest supported PowerShell (7.4.6), because each pwsh
release bundles a different JsonSchema.Net.

In addition, where relevant:

6. **Import-profile schema validation**: once a JSON Schema for profiles
   exists, every example in `profiles/` validates against it.
7. **Integration tests** (`tests/Integration`): these need a dedicated
   SharePoint Online *test* list and are opt-in. Run them when `src/SharePoint/`,
   the write path or the batching logic changed. They must show that items
   that were already in the list are unchanged. Tenant data cannot be
   reproduced, so do not use an end-to-end run as the only evidence. Isolate the
   effect of the change with a unit test as well.

Run only what is relevant to the branch, **but never skip a validator
whose input changed**. If a check was skipped, say so in the session log.

## Dependency pins

| What | Pin location | Bump procedure |
|---|---|---|
| PowerShell modules | `build/dependencies.psd1` | edit the version, run `Install-Dependencies.ps1`, run the checks |
| OpenSpec CLI | `package.json` (exact, no `^`) + `package-lock.json` | `npm install --save-exact -D @fission-ai/openspec@X`, then `npx openspec update`, run `openspec validate --all --strict` |
| pwsh, Node | `flake.lock` | `nix flake update`, re-run the checks |

Every deliberate bump gets a `SESSION_LOG.md` entry that says **why**: a
needed feature, a stricter validation rule, a breaking change. Then the next
bump is not a surprise. Current rationale:

- **OpenSpec 2.3.0** (pinned 2026-12-09): latest at setup time. In 2.x,
  workflows are skills (`/openspec-propose` …), not 1.x `/opsx:*` commands.
  Since 2.1, init installs skills globally unless `--scope project` is given,
  which this repo uses. Since 2.1.1, `--strict` warns when a MODIFIED
  requirement grows past 500 characters. Before bumping, read the changelog for
  validation-rule changes, because `--strict` turns warnings into failures.
