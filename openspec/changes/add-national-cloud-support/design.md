# Design

## Context

`src/SharePoint/Connection.ps1` checks the site with
`Test-SharePointOnlineUrl` (host `^[a-z0-9-]+\.sharepoint\.com$`) in
`Assert-ImportTargetSite`, before any PnP cmdlet runs. That covers the
`-SiteUrl`/profile `siteUrl` and, for `-Connection`, the connection's
`Url`. `Connect-ImportTarget` then picks the given connection, the current
PnP connection to the same site, a cached one, or calls
`Connect-PnPOnline` with `-Url`, `-ClientId`, `-Tenant` and one sign-in
method. It never passes `-AzureEnvironment`, so PnP uses `Production`.

PnP.PowerShell 3.5.0's `-AzureEnvironment` accepts `Production`, `PPE`,
`China`, `Germany`, `USGovernment`, `USGovernmentHigh`,
`USGovernmentDoD`, `BleuCloud`, `DelosCloud`, `GovSGCloud` and `Custom`.
PnP.Framework 3.5.0 maps them to the sign-in hosts
`login.microsoftonline.us` (GCC High, DoD), `login.chinacloudapi.cn`
(China) and the matching Graph hosts.

## Goals / Non-Goals

**Goals:**

- Import into GCC High, DoD and China sites with the same parameters,
  profiles and sign-in methods as worldwide sites.
- Keep the URL check before any sign-in, and keep it strict.
- No new option: the cloud follows from the site URL.

**Non-Goals:**

- On-premises, `sharepoint.de`, `BleuCloud`, `DelosCloud`, `GovSGCloud`,
  `Custom`.
- Recording the cloud in the report: the site URL in the report already
  names it.

## Decisions

### D1: One host-suffix table, in a data file

New `src/SharePoint/Clouds.psd1`, loaded like `ExcludedFields.psd1`:

```powershell
@{
    Clouds = @(
        @{ HostSuffix = 'sharepoint.com';     AzureEnvironment = 'Production';       Name = 'worldwide' }
        @{ HostSuffix = 'sharepoint.us';      AzureEnvironment = 'USGovernmentHigh'; Name = 'US Government GCC High' }
        @{ HostSuffix = 'sharepoint-mil.us';  AzureEnvironment = 'USGovernmentDoD';  Name = 'US Government DoD' }
        @{ HostSuffix = 'sharepoint.cn';      AzureEnvironment = 'China';            Name = 'China (21Vianet)' }
    )
}
```

A new `Get-SharePointCloud -Url` returns the matching entry or `$null`:
`https` scheme and host `^[a-z0-9-]+\.<escaped suffix>$`,
case-insensitive. `Test-SharePointOnlineUrl` becomes
`$null -ne (Get-SharePointCloud $Url)`, so the URL check and the cloud
lookup can never disagree. The `SiteNotSupported` message is built from the
table ("Supported: https://<tenant>.sharepoint.com/..., https://<tenant>.sharepoint.us/..., ...").

Alternative: a hard-coded `switch` in `Connection.ps1`. Rejected: the table
is data, and adding a cloud later should be a one-line change with no code.

### D2: The cloud follows the host; no parameter

The site URL already identifies the cloud unambiguously; a separate
`-AzureEnvironment` option could only contradict it. A user whose cloud is
not in the table cannot use the importer either way, because the URL check
rejects the host.

GCC (moderate) tenants use `sharepoint.com` and the worldwide sign-in, so
they need nothing new. PnP's `USGovernment` value is not used.

### D3: Pass `-AzureEnvironment` only outside `Production`

`Connect-ImportTarget` adds `AzureEnvironment = <entry>` to the
`Connect-PnPOnline` arguments only when it is not `Production`. Worldwide
sign-ins call PnP exactly as before, which keeps the existing unit tests
and the (not yet run) worldwide integration tests valid unchanged.

The verbose sign-in line names the cloud for national clouds
("Signing in to https://contoso.sharepoint.us/sites/pmo (Interactive,
US Government GCC High, client ID ...)").

### D4: Existing connections are used as they are

`-Connection`, the current PnP connection and the session cache are not
touched: the caller (or an earlier import) already signed in to the right
cloud. The cache key stays the normalized site URL; a URL can only belong
to one cloud, so no cloud needs to be part of the key.

## Risks / Trade-offs

- [No national-cloud tenant to test against] → Unit tests prove that the
  right `-AzureEnvironment` is passed for each host and that nothing is
  passed for `sharepoint.com`. The docs say the national clouds are
  supported by host mapping and PnP, but not yet verified against a real
  tenant, and ask for reports.
- [Host suffixes could change, or a cloud could use more than one] → The
  table is the only place to change. The ones listed are the documented
  SharePoint Online host names for these clouds.
- [The DoD/GCC High split rests on the host alone] → `sharepoint.us` is
  GCC High and `sharepoint-mil.us` is DoD; if a tenant ever needs the other
  value, `-Connection` with the caller's own `Connect-PnPOnline` is the
  escape hatch, because existing connections are used as they are.
