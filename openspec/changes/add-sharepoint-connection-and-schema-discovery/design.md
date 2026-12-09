# Design

## Context

PnP.PowerShell 3.5.0 is pinned (`build/dependencies.psd1`). Since
PnP.PowerShell 2.x/3.x, the shared multi-tenant "PnP Management Shell" Entra
app is no longer available, so every interactive login needs the tenant's own
app registration (`-ClientId`). Azure ACS app-only authentication (client
secrets) is retired for SharePoint Online. The public command
`Import-SPListData` and the module skeleton come from the `import-command`
change. Motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- One connection code path that the dry run and the real import share.
- A plain, implementation-independent field descriptor that the converter,
  resolver and validation changes can rely on, and that a C# port can mirror.
- Unit tests that run without a tenant.

**Non-Goals:**

- Caching schemas between runs. A stale schema is a correctness risk, and one
  `Get-PnPField` call per run is cheap.
- Retry and throttling policy (`import-execution`).

## Decisions

### D1: Connection resolution order

```text
-Connection given?                  -> use it
else current PnP connection to the
     same site (URL compared without
     trailing slash, case-insensitive)? -> use it
else connection cached by this module
     for that site in this session?  -> use it
else connect from parameters:
     certificate (thumbprint|file) + ClientId + Tenant -> app-only
     -DeviceLogin + ClientId                          -> device code
     ClientId                                          -> interactive
     nothing                                           -> error (spec)
```

Connections the module creates are kept in a module-scoped dictionary keyed
by the normalized site URL and requested with `-ReturnConnection`, so the
importer never replaces a connection the user set up for other work.
Rejected: always calling `Connect-PnPOnline` without `-ReturnConnection`. It
would overwrite the user's current connection as a side effect.

### D2: Never pass `-PersistLogin`; no client-secret path

PnP 3 can cache tokens on disk with `-PersistLogin`. The spec forbids
persistent token caches, so the parameter is never used. No `-ClientSecret`
parameter exists, because ACS app-only is retired and secrets in command lines
end up in shell history. A certificate file password is a `[securestring]`
parameter that has no profile key.

### D3: Profile secret guard by key name

Before connecting, the profile's keys are checked against a deny list
(`password`, `secret`, `clientSecret`, `certificatePassword`, `token`,
`accessToken`, `refreshToken`, and any key containing `password`, `secret` or
`token`, case-insensitive). On a match, the profile is rejected and the key,
not the value, is named. The full profile schema validation belongs to
`import-profiles`. This guard is the connection's own defence in depth.

### D4: SharePoint Online URL check

`[uri]` parse, scheme `https`, and a host that matches
`^[a-z0-9-]+\.sharepoint\.com$` (case-insensitive). `-admin` and `-my` hosts
are accepted by the pattern, but list resolution will fail on them in the
normal way. National clouds (`sharepoint.us`, `sharepoint.cn`,
`sharepoint.de`) are out of scope for V1. Adding them later means a pattern
change plus passing `-AzureEnvironment`.

### D5: Descriptor built from `Get-PnPField -List`, not from `Get-PnPList` views

`Get-PnPField -List <list>` returns typed CSOM field objects (`FieldChoice`,
`FieldLookup`, `FieldUser`, `TaxonomyField`, `FieldNumber`, `FieldDateTime`,
`FieldText`, …). The descriptor copies plain values out of them:

| Descriptor property | Source |
|---|---|
| `DisplayName`, `InternalName`, `Type`, `Required`, `ReadOnly`, `Hidden`, `DefaultValue` | `Title`, `InternalName`, `TypeAsString`, `Required`, `ReadOnlyField`, `Hidden`, `DefaultValue` |
| `Choices`, `FillInChoice` | `FieldChoice` / `FieldMultiChoice` |
| `MaxLength` | `FieldText.MaxLength` |
| `MinimumValue`, `MaximumValue` | `FieldNumber` / `FieldCurrency` |
| `DateOnly` | `FieldDateTime.DisplayFormat -eq DateOnly` |
| `AllowMultipleValues` | `FieldLookup` / `FieldUser` / `TaxonomyField` / `TypeAsString` suffix `Multi` |
| `EnforceUniqueValues` | `Field.EnforceUniqueValues` |
| `LookupList`, `LookupField` | `FieldLookup.LookupList`, `LookupField` |
| `UserSelectionMode`, `UserSelectionGroup` | `FieldUser.SelectionMode`, `SelectionGroup` |
| `TermSetId`, `TermStoreId` | `TaxonomyField.TermSetId`, `SspId` |
| `RichText` | `FieldMultiLineText.RichText` |
| `ShowAsPercentage` | `FieldNumber.ShowAsPercentage` |
| `Indexed` | `Field.Indexed` (used by the opt-in duplicate check) |
| `LookupWebId` | `FieldLookup.LookupWebId` |
| `AnchorId` | `TaxonomyField.AnchorId` |
| `Writable`, `ExclusionReason`, `Supported` | derived (D6, D7) |

The site-level time zone (`Web.RegionalSettings.TimeZone`, as a Windows
time-zone ID) is read once with the fields and handed to value conversion,
which maps it to the platform's time-zone database (see
`add-value-converters`).

Each descriptor is a `[pscustomobject]` with only these primitive
properties, with no live CSOM objects. That keeps descriptors serializable
for reports and test fixtures, and lets tests build them by hand. Rejected:
passing CSOM field objects downstream. Every converter test would then need
CSOM types loaded.

### D6: Exclusion rules evaluated in a fixed order

The first matching rule gives the reason: `read-only` → `hidden` →
`system-field` (internal-name list) → `computed-type` (type list). The
lists live in one data file (`src/SharePoint/ExcludedFields.psd1`) so they
can be reviewed and extended without code changes. The spec fixes the V1
minimum, and additions need a spec change.

### D7: "Supported" asks the converter registry

`Supported = $true` when the `value-conversion` registry has a converter for
`Type`. Schema discovery does not hard-code the list of supported types, so a
new converter automatically makes its type supported.

### D8: Permission check via `EffectiveBasePermissions`

The list's `EffectiveBasePermissions` is loaded, and the result of
`Has([Microsoft.SharePoint.Client.PermissionKind]::AddListItems)` decides
the warning (dry run) or the error (real import, before the first write).

## Risks / Trade-offs

- [Customers without an app registration cannot log in at all] → the error
  message links to the documentation that shows how to register an app with
  the minimal delegated permission (`AllSites.Write`, or
  `Sites.Selected` for app-only). The documentation is a task here.
- [PnP 3 field object shapes change between versions] → descriptor building
  is covered by unit tests with mocked field objects and by one opt-in
  integration test against a real test list that has one field of every
  supported type.
- [A field marked writable can still be rejected by SharePoint at write time,
  for example by validation formulas or unique-value conflicts] → that is a
  per-record `Failed` outcome during execution, not a schema-discovery
  concern. `EnforceUniqueValues` is exposed so `record-validation` can at
  least detect duplicates within the source.

## Migration Plan

None. This is greenfield code.

## Open Questions

- Should national clouds be added in V1.x? That would only extend the URL
  pattern and pass `-AzureEnvironment`. It changes no other behavior.
