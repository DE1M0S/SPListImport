# Spec Delta

## MODIFIED Requirements

### Requirement: Save the confirmed mapping as a profile
When the user asks to save a profile, the importer SHALL write the source options, the target site and list, the final manual mapping, including ignored fields, and the run's non-secret connection settings to the given path. It SHALL NOT write credentials, secrets or tokens, and SHALL NOT overwrite an existing file without confirmation.

#### Scenario: New profile
- **WHEN** the user confirms a mapping interactively and saves it to `projects.profile.json`
- **THEN** the file contains the site, the list, the source options and every confirmed mapping, and no secret values

#### Scenario: Existing file
- **WHEN** the target path already exists
- **THEN** the importer asks for confirmation and leaves the file unchanged if the user declines

#### Scenario: Saved connection settings
- **WHEN** the run signed in with a client ID, a tenant and a certificate file protected by a password, and the user saves a profile
- **THEN** the file has `schemaVersion` 2 and a `connection` object with the client ID, tenant and certificate path, and does not contain the password

#### Scenario: No connection settings to save
- **WHEN** the run used an existing connection object and the user saves a profile
- **THEN** the file has `schemaVersion` 1 and no `connection` object
