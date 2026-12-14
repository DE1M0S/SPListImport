# Spec Delta

## ADDED Requirements

### Requirement: User display name option
`options` MAY contain `resolveUserDisplayNames`, a boolean, in every profile version. Without it, the default `false` applies. The command-line switch `-ResolveUserDisplayNames` SHALL override the profile's value, and `-ResolveUserDisplayNames:$false` SHALL turn it off.

#### Scenario: Option from the profile
- **WHEN** a profile contains `"options": {"resolveUserDisplayNames": true}` and the command line does not set the switch
- **THEN** person values are matched by display name

#### Scenario: Turned off on the command line
- **WHEN** the profile sets `resolveUserDisplayNames` to `true` and the command line sets `-ResolveUserDisplayNames:$false`
- **THEN** display names cause `user-identifier-invalid`

#### Scenario: Wrong type
- **WHEN** a profile contains `"options": {"resolveUserDisplayNames": "yes"}`
- **THEN** loading fails and the error points to `/options/resolveUserDisplayNames`
