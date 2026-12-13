# Proposal

## Why

The importer rejects every site outside `https://<tenant>.sharepoint.com`,
so tenants in the US government clouds (GCC High, DoD) and in the China
cloud (operated by 21Vianet) cannot use it at all. Their SharePoint
Online behaves the same; only the host name and the sign-in endpoints
differ. PnP.PowerShell already supports these clouds through
`Connect-PnPOnline -AzureEnvironment`. Deferred as "Later: national clouds
for `sharepoint-connection`" in `TODO.md`, and noted as an open question in
`add-sharepoint-connection-and-schema-discovery` (design D4).

## What Changes

- The site URL check also accepts these SharePoint Online hosts:

  | Host | Cloud | PnP `-AzureEnvironment` |
  |---|---|---|
  | `<tenant>.sharepoint.com` | worldwide, including GCC (moderate) | `Production` (as today) |
  | `<tenant>.sharepoint.us` | US Government GCC High | `USGovernmentHigh` |
  | `<tenant>.sharepoint-mil.us` | US Government DoD | `USGovernmentDoD` |
  | `<tenant>.sharepoint.cn` | China (21Vianet) | `China` |

- The cloud comes from the site's host. There is no new parameter or
  profile key: when the importer signs in itself, it passes the matching
  `-AzureEnvironment` to `Connect-PnPOnline`. With `-Connection` or an
  existing PnP connection, the caller chose the cloud already.
- Every other host is still rejected before any sign-in. The message now
  lists the supported host forms.
- The sign-in method, client ID, tenant and certificate rules are
  unchanged; they apply the same way in every supported cloud.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `sharepoint-connection`: the requirement "SharePoint Online only" accepts
  the national-cloud hosts above and signs in to the matching cloud.

`sharepoint-connection` has no main spec yet: it is defined by the active
change `add-sharepoint-connection-and-schema-discovery`, which waits for the
tenant integration tests. This change must be archived after that one, so
that the requirement it modifies exists in the main spec. Historical
source: req-de.md §2 and §7 (SharePoint Online as the only target), which
did not mention national clouds.

Out of scope:

- SharePoint Server (on-premises) and the retired Microsoft Cloud
  Deutschland (`sharepoint.de`): still rejected.
- The newer sovereign clouds PnP knows (`BleuCloud`, `DelosCloud`,
  `GovSGCloud`) and `Custom` endpoints: their SharePoint host names are not
  documented well enough to check them; they can be added the same way
  later.
- A parameter or profile key to choose the cloud by hand.
- Integration tests in a national cloud: no such tenant is available. The
  behavior is covered by unit tests with the PnP mocks, and the docs say it
  has not been verified against a real national-cloud tenant.

## Impact

- Safety guarantees: none. Insert-only, dry-run default and
  validation-first are unchanged; only which sites can be reached changes.
  Secrets: unchanged, the cloud name is not a secret.
- Code: `src/SharePoint/Connection.ps1` (URL check, cloud lookup,
  `-AzureEnvironment` on sign-in) and a new data file
  `src/SharePoint/Clouds.psd1` (host suffix → cloud).
- Tests: `tests/Unit/SharePoint/Connection.Tests.ps1`.
- Docs: `docs/sharepoint-connection.md`, README (supported targets,
  Changed note).
