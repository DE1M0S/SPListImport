# Design

## Context

The guarantees cut across `import-command` (the `-Execute` gate), the
`import-execution` writer, `import-profiles` (loading), `field-resolvers`
(user resolution), `record-validation` (duplicate check) and
`import-reporting` (logs). This change specifies them in one place and adds
the enforcement that does not belong to any single stage.

## Goals / Non-Goals

**Goals:**

- Every guarantee can be checked by an automated test.
- Defense in depth: a single bug in one stage should not be enough to break
  a guarantee.

**Non-Goals:**

- Protecting against a malicious user who edits the module code.
- Tenant-side permission management (least-privilege app registration
  belongs to `sharepoint-connection` docs).

## Decisions

### D1: Write allow-list in the SharePoint layer

`src/SharePoint/` is the only place that calls PnP write cmdlets, and the
only one it uses for content is `Add-PnPListItem`. A Pester "architecture
test" scans `src/` for calls to the PnP verbs `Set-`, `Remove-`, `New-`
(except `New-PnPBatch`), `Add-` (except `Add-PnPListItem`), `Clear-`, `Move-`
and `Invoke-PnPSPRestMethod`, and fails if any are found. Rejected: relying on
code review alone.

### D2: ShouldProcess in `Import-SPListData`

`SupportsShouldProcess`, `ConfirmImpact = 'High'`. Before the write stage the
engine calls `$PSCmdlet.ShouldProcess("<list> on <site>", "Create <n> items")`.
With `-WhatIf` the result is equivalent to a dry run. `-Execute` without
confirmation at a default `$ConfirmPreference` prompts. `-Confirm:$false`
skips it. Profiles have no influence on either.

### D3: Secret-like profile keys

Rejected case-insensitively at any nesting level: names containing `password`,
`secret`, `token`, `clientsecret`, `certificatepassword`, `privatekey`,
`apikey`, `accesskey`. Only the key path is reported. Rejected: scanning values
for secret-looking strings, which produces false positives on data mappings.
Certificate *paths* or thumbprints are allowed (they are not secrets) if
`sharepoint-connection` supports them.

### D4: Log sanitizing

Issues carry a code, a field, a locator and a message template. Values are
interpolated only for the issue codes whose template declares the value
necessary (for example `choice-value-not-allowed` shows the offending value
so the user can fix it). The report writer has no access to the full record
when writing a log line. Rejected: a regex scrubber for e-mail addresses,
which is incomplete and would also hide values the user needs.

### D5: Duplicate awareness is an option, enforced by availability

`record-validation` owns the duplicate check (key fields, matching rules).
This capability requires that the check is *available* for every executing
run into a non-empty list. When the check is not enabled, the confirmation
prompt (D2) states the number of existing items in the list, so a re-run is
never silent. Making the check mandatory was rejected: req-de.md §10.6 makes
it optional for V1, and many lists legitimately get repeated, identical
entries.

### D6: The user-registration side effect

PnP resolves person values (e-mail/login) by ensuring the user on the site
when the item is written. That adds the user to the site's hidden user list,
which is a change outside list items. It is unavoidable for person fields,
standard SharePoint behavior, and does not grant permissions. It is therefore
allowed and reported, but never in a dry run (`dry-run` capability).

## Risks / Trade-offs

- [The architecture scan (D1) can be bypassed by dynamic invocation] → this
  is guarded against mistakes, not malice (see Non-Goals).
- [Document-library detection depends on `BaseTemplate` / `BaseType`] →
  checked in schema discovery, with a unit test using a mocked library.

## Migration Plan

None. This is greenfield code. A future upsert change must add MODIFIED
requirements to `import-safety` explicitly. It cannot be implemented only
in the writer, because the D1 architecture test would fail.
