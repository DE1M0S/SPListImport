# Spec Delta

## MODIFIED Requirements

### Requirement: User identifiers
User values SHALL be e-mail addresses, user principal names or claims login names, matched case-insensitively. Any other value SHALL cause the error `user-identifier-invalid`, unless display names are resolved on request (see "User display names on request"). A value that matches no user SHALL cause `user-not-found`, and one that matches several SHALL cause `user-ambiguous`.

#### Scenario: E-mail address
- **WHEN** the value `adele.vance@contoso.example.com` is mapped to a User field and that user exists
- **THEN** the field is written with that user

#### Scenario: Display name
- **WHEN** the value `Adele Vance` is mapped to a User field and display names are not resolved
- **THEN** the record gets the error `user-identifier-invalid`

## ADDED Requirements

### Requirement: User display names on request
When `resolveUserDisplayNames` is on, a person value that is no user identifier and no allowed site group name SHALL be matched by display name against the site users and against the tenant directory. Only exact matches SHALL count, ignoring case and surrounding spaces. Exactly one distinct person SHALL resolve the value.

#### Scenario: Site user by display name
- **WHEN** display names are resolved and the value `Adele Vance` matches exactly one site user and no other person in the directory
- **THEN** the field is written with that user

#### Scenario: Directory user by display name
- **WHEN** display names are resolved and `Megan Bowen` is in the directory but not yet in the site
- **THEN** the record is valid with the warning `user-will-be-added`

#### Scenario: Similar name only
- **WHEN** display names are resolved and the directory suggests `Adele Vance-Smith` for the value `Adele Vance`, but no person has exactly that name
- **THEN** the record gets the error `user-not-found`

#### Scenario: Group name still wins
- **WHEN** display names are resolved, the field allows groups, and the value `Project Owners` is the name of a site group
- **THEN** the field is written with that group

### Requirement: Display name ambiguity
A display name that matches more than one distinct person SHALL cause `user-ambiguous`. This SHALL hold when the persons are found in the same source and when one is a site user and another is only in the directory.

#### Scenario: Two site users with the same name
- **WHEN** display names are resolved and two site users are named `Alex Wilber`
- **THEN** the record gets the error `user-ambiguous`

#### Scenario: Site user and another directory user
- **WHEN** display names are resolved, one site user is named `Alex Wilber`, and the directory has a second, different `Alex Wilber`
- **THEN** the record gets the error `user-ambiguous`

### Requirement: Display name matches noted in the report
When at least one person value was resolved by display name, the report SHALL note the number of such values and the number of distinct display names. The note SHALL NOT contain the names.

#### Scenario: Note in the report
- **WHEN** a run resolves 2,600 person values by display name, using 410 distinct names
- **THEN** the report notes 2,600 values and 410 distinct display names, and no name appears in the note
