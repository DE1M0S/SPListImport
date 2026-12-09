# Proposal

## Why

req-de.md §7 lists safety and data-integrity rules, §1.2 lists V1 non-goals,
§9 demands that integration tests prove existing items are untouched, and
§10.4-10.6 make validation-first, dry run and idempotency awareness
binding principles. These are spread over several stages today. If they are
not written down as one testable capability, a later change (for example
upsert) could weaken them without anyone noticing.

## What Changes

- One capability `import-safety` that states the guarantees in an
  observable form:
  - **Insert only:** the only change to list content is creating new items
    in the target list. No update, delete or schema change, ever.
  - **Explicit execution:** dry run is the default. A real import needs the
    `-Execute` switch on the command line and passes a ShouldProcess
    confirmation (ConfirmImpact High), which `-Confirm:$false` can suppress
    for automation. Import profiles can never enable a real import.
  - **Validation first:** no write before all records are validated.
  - **No secrets:** profiles, logs and reports never contain passwords,
    tokens, client secrets or certificate private keys. A profile containing
    secret-like keys is refused.
  - **Minimal personal data in logs:** issue messages name fields and
    locators and do not repeat source values unless needed.
  - **Re-runs are not silently duplicating:** when items may already exist,
    the user can always detect potential duplicates before writing.
  - **Out-of-scope operations are refused** with a clear message
    (attachments, document libraries).
  - **Verified by integration tests:** a required test proves that existing
    items are unchanged after an import.
- **Deviation from req-de.md §6:** the profile example contains
  `"dryRun": true`. Profiles get no `dryRun` key, because a file must not be
  able to switch a run to a real import.
- One documented side effect: setting a person field can add that user to
  the site's user list, which SharePoint does when a user is first used on a
  site. This is allowed only in executing runs and is reported.

Out of scope: the duplicate check itself (`record-validation` owns it), the
`-Execute` parameter mechanics (`import-command`), authentication methods
(`sharepoint-connection`), update/upsert (a later change that must amend this
capability explicitly).

## Capabilities

### New Capabilities

- `import-safety`: the cross-cutting guarantees of every import, covering
  insert-only, explicit and confirmed execution, validation-first, secret
  handling, personal-data minimization in logs, duplicate awareness on
  re-runs, refusal of out-of-scope targets, and their verification by
  integration tests.

### Modified Capabilities

None.

## Impact

- Implements req-de.md §7 fully, §1.2 (non-goals as observable refusals
  where they can be observed), §9 (the "existing items unchanged" test
  requirement) and §10.4-10.6. Deviates from §6 (no `dryRun` profile key).
- Code: a guard in `src/Core/ImportEngine.psm1` (ShouldProcess, target
  checks), a secret-key check in profile loading, log sanitizing in
  `src/Reporting/`; Pester tests; one mandatory integration test.
- Other changes must respect these requirements:
  - `import-profiles`: no `dryRun` key; secret-like keys are refused.
  - `field-resolvers`: read-only in a dry run.
  - `record-validation`: offers the duplicate check.
  - `import-reporting`: follows the log rules.
- **Safety guarantees:** this change *is* the specification of them. It
  strengthens them and weakens nothing.
