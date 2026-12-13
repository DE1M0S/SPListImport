# Spec Delta

## MODIFIED Requirements

### Requirement: SharePoint Online only
The importer SHALL accept only SharePoint Online site URLs: `https://<tenant>.sharepoint.com/...` (worldwide), `https://<tenant>.sharepoint.us/...` (US Government GCC High), `https://<tenant>.sharepoint-mil.us/...` (US Government DoD) and `https://<tenant>.sharepoint.cn/...` (China). Any other URL, including SharePoint Server hosts, SHALL fail before any authentication attempt, with a message that lists the supported host forms.

#### Scenario: On-premises URL
- **WHEN** the target site URL is `https://sharepoint.contoso.local/sites/projects`
- **THEN** the import stops before any login prompt and states that only SharePoint Online is supported, listing the supported host forms

#### Scenario: Online URL
- **WHEN** the target site URL is `https://contoso.sharepoint.com/sites/projects`
- **THEN** the URL is accepted

#### Scenario: National-cloud URL
- **WHEN** the target site URL is `https://contoso.sharepoint.us/sites/projects`, `https://contoso.sharepoint-mil.us/sites/projects` or `https://contoso.sharepoint.cn/sites/projects`
- **THEN** the URL is accepted

#### Scenario: Retired or unknown cloud host
- **WHEN** the target site URL is `https://contoso.sharepoint.de/sites/projects`
- **THEN** the import stops before any login prompt, as for any other unsupported host

## ADDED Requirements

### Requirement: Sign-in to the site's cloud
When the importer signs in itself, it SHALL sign in to the cloud that the site's host belongs to: worldwide for `sharepoint.com`, US Government GCC High for `sharepoint.us`, US Government DoD for `sharepoint-mil.us`, China for `sharepoint.cn`. The cloud SHALL follow from the site URL alone; there is no separate setting for it. A connection passed by the caller, or the session's current connection, SHALL be used as it is.

#### Scenario: GCC High sign-in
- **WHEN** the user imports into `https://contoso.sharepoint.us/sites/projects` with a client ID and no existing connection
- **THEN** the importer signs in against the US Government GCC High cloud, with the same sign-in method it would use for a worldwide site

#### Scenario: Worldwide sign-in unchanged
- **WHEN** the user imports into `https://contoso.sharepoint.com/sites/projects` with a client ID and no existing connection
- **THEN** the importer signs in against the worldwide cloud, as before this change

#### Scenario: Existing national-cloud connection
- **WHEN** the user passes a connection to `https://contoso.sharepoint.cn/sites/projects`
- **THEN** the importer uses that connection without signing in again
