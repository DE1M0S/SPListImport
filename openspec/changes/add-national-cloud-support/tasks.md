# Tasks

## 1. Cloud lookup and URL check

- [ ] 1.1 Add `src/SharePoint/Clouds.psd1` (D1) and `Get-SharePointCloud` in `src/SharePoint/Connection.ps1`; base `Test-SharePointOnlineUrl` on it and build the `SiteNotSupported` message from the table; Pester tests: each supported host form is accepted and maps to its cloud (mixed case, trailing slash), and `sharepoint.de`, on-premises, `http://`, `contoso.sharepoint.us.example.com` and look-alike hosts are rejected before any PnP cmdlet is called, with the message listing the supported host forms

## 2. Sign-in

- [ ] 2.1 Pass `-AzureEnvironment` to `Connect-PnPOnline` for national-cloud sites only (D3) and name the cloud in the verbose sign-in line; tests with the PnP mocks: `USGovernmentHigh`, `USGovernmentDoD` and `China` are passed for the three hosts with each sign-in method, no `-AzureEnvironment` for `sharepoint.com`, and `-Connection` / the current connection to a national-cloud site is used without `Connect-PnPOnline` (D4)

## 3. Docs and wrap-up

- [ ] 3.1 Document the supported clouds in `docs/sharepoint-connection.md` (host table, no extra parameter, app registration in the national cloud's Entra ID, not yet verified against a real national-cloud tenant, `-Connection` as the escape hatch) and update the README's supported-targets line plus a "Changed" note
- [ ] 3.2 Run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass; update `TODO.md` (remove "national clouds" from the "Later" item, add a Done entry)

## Workflow follow-up

- Archive after the user merges the implementation PR and after
  `add-sharepoint-connection-and-schema-discovery` is archived (that change
  waits for the tenant integration tests), so `sharepoint-connection` has a
  main spec for the modified requirement.
