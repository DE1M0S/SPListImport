# Spec Delta

## Purpose

Establishes and reuses the connection from SPListImport to a SharePoint
Online site, using the supported authentication methods and never persisting
secrets.

## ADDED Requirements

### Requirement: SharePoint Online only
The importer SHALL accept only target site URLs of the form `https://<tenant>.sharepoint.com/...`. Any other URL, including SharePoint Server and national-cloud hosts, SHALL fail before any authentication attempt, with a message that only SharePoint Online is supported.

#### Scenario: On-premises URL
- **WHEN** the target site URL is `https://sharepoint.contoso.local/sites/projects`
- **THEN** the import stops before any login prompt and states that only SharePoint Online is supported

#### Scenario: Online URL
- **WHEN** the target site URL is `https://contoso.sharepoint.com/sites/projects`
- **THEN** the URL is accepted

### Requirement: Reuse an existing connection
If the caller passes a connection object, the importer SHALL use it. Otherwise, if the session's current PnP connection points to the target site, the importer SHALL use that connection without prompting.

#### Scenario: Connected beforehand
- **WHEN** the user has run `Connect-PnPOnline` to `https://contoso.sharepoint.com/sites/projects` and then imports into a list on that site
- **THEN** no new login happens and the existing connection is used

### Requirement: Interactive and device-code login
When no usable connection exists, the importer SHALL connect with interactive browser login, or with device-code login if requested, using the Entra ID application (client) ID that the caller provides.

#### Scenario: Interactive login
- **WHEN** the user imports with a site URL and a client ID and no existing connection
- **THEN** a browser login for that application is started, and after it succeeds the import continues

#### Scenario: Device-code login on a headless machine
- **WHEN** the user requests device-code login
- **THEN** the importer shows the device code and verification URL and waits for the login to complete

#### Scenario: Missing client ID
- **WHEN** no usable connection exists and no client ID is given
- **THEN** the import fails before any login and explains that an Entra ID app registration client ID is required

### Requirement: App-only login with a certificate
The importer SHALL support app-only login with an Entra ID app registration, a tenant and a certificate, given either as a certificate-store thumbprint or as a certificate file. A certificate file password SHALL only be accepted as a secure string, at run time, never from a profile.

#### Scenario: Unattended import
- **WHEN** the user imports with a client ID, a tenant and a certificate thumbprint present in the certificate store
- **THEN** the importer connects without any prompt

#### Scenario: Password in a profile
- **WHEN** an import profile contains a certificate password, client secret, or access token
- **THEN** the profile is rejected before connecting, and the error names the offending key but not its value

### Requirement: Connection reuse within a session
A connection the importer created SHALL be reused for later imports to the same site in the same PowerShell session, without a new login.

#### Scenario: Two imports in a row
- **WHEN** the user runs two imports into lists of the same site in one session and logged in interactively for the first
- **THEN** the second import does not prompt for a login

### Requirement: No persisted secrets or tokens
The importer SHALL NOT write passwords, client secrets, certificate passwords, access tokens or refresh tokens to profiles, logs, reports or any file, and SHALL NOT enable a persistent token cache.

#### Scenario: Report after app-only login
- **WHEN** an import connected with a certificate completes
- **THEN** the report and the log name the site, list and client ID, and contain no token or secret

### Requirement: Target list resolution
The importer SHALL resolve the target list by title, server-relative URL or ID on the connected site. If the list does not exist, is a document library, or cannot be read with the connection's permissions, the import SHALL fail before any record is converted, with a message that says which of these applies.

#### Scenario: List not found
- **WHEN** the target list `Projcts` does not exist on the site
- **THEN** the import fails before converting any record and states that the list was not found on the site

#### Scenario: Document library as target
- **WHEN** the target is the document library `Shared Documents`
- **THEN** the import fails and states that document libraries are not supported in V1

### Requirement: Add permission checked before writing
The importer SHALL determine whether the connected identity may add items to the target list. A dry run SHALL report missing permission as a warning, and a real import SHALL fail before the first write if the permission is missing.

#### Scenario: Read-only user, dry run
- **WHEN** a user with read-only access runs a dry run
- **THEN** the dry run completes and warns that the identity cannot add items to the list

#### Scenario: Read-only user, real import
- **WHEN** the same user runs a real import
- **THEN** the import stops before creating any item and reports the missing permission
