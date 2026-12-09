# Spec Delta

## Purpose

Resolves source values for people, lookup and managed-metadata fields into the
identifiers SharePoint stores. Unresolvable or ambiguous values are reported
before anything is written.

## ADDED Requirements

### Requirement: Resolution before any write
User, lookup and taxonomy values SHALL be resolved for all records before the first item is written, in a dry run as well as in a real import. A value that cannot be resolved SHALL make its record invalid.

#### Scenario: Unknown user found in the dry run
- **WHEN** a dry run contains a record whose user value does not resolve
- **THEN** the dry run reports that record as invalid, before any import is started

### Requirement: Resolvers never create data
Resolvers SHALL only read users, groups, lookup list items and terms. They SHALL NOT create, change or delete them. The only exception is the user addition defined in "Users not yet in the site".

#### Scenario: Unknown term in an open term set
- **WHEN** a value names a term that does not exist, and the term set allows new terms
- **THEN** no term is created and the record gets the error `term-not-found`

### Requirement: User identifiers
User values SHALL be e-mail addresses, user principal names or claims login names, matched case-insensitively. Any other value SHALL cause the error `user-identifier-invalid`. A value that matches no user SHALL cause `user-not-found`, and one that matches several SHALL cause `user-ambiguous`.

#### Scenario: E-mail address
- **WHEN** the value `adele.vance@contoso.example.com` is mapped to a User field and that user exists
- **THEN** the field is written with that user

#### Scenario: Display name
- **WHEN** the value `Adele Vance` is mapped to a User field
- **THEN** the record gets the error `user-identifier-invalid`

### Requirement: Groups in people fields
If the field allows people and groups, a value that exactly matches the name of a SharePoint group of the site SHALL resolve to that group. If the field allows people only, a group name SHALL cause the error `user-identifier-invalid`.

#### Scenario: Group allowed
- **WHEN** the value `Project Owners` is mapped to a field that allows groups, and that site group exists
- **THEN** the field is written with that group

### Requirement: Selection group restriction
If the field restricts selection to the members of a SharePoint group, a user who is not a member of that group SHALL cause the error `user-not-in-selection-group`.

#### Scenario: Outside the allowed group
- **WHEN** a field allows only members of `Project Members` and the user is not a member
- **THEN** the record gets the error `user-not-in-selection-group`

### Requirement: Users not yet in the site
A user who resolves in the directory but has never been added to the site SHALL be valid, with the warning `user-will-be-added`. During a real import, that user SHALL be added to the site before the item is written, and the import report SHALL list each such addition. A dry run SHALL NOT add users.

#### Scenario: Dry run
- **WHEN** a dry run resolves a directory user who is not yet in the site
- **THEN** the record is valid with the warning `user-will-be-added`, and the site's users are unchanged

### Requirement: Lookup key field
A lookup value SHALL be matched against the lookup list field named for the target field in `lookupKeyFields`, or, if none is named, against the lookup field's own display field. The key field SHALL be a text, number, integer, choice or ID field. Otherwise the import SHALL stop before validation with an error naming the field.

#### Scenario: Configured key field
- **WHEN** `lookupKeyFields` maps `Project` to `ProjectCode` and the value is `P-0042`
- **THEN** the lookup resolves to the item of the lookup list whose `ProjectCode` is `P-0042`

### Requirement: Lookup matching
Text keys SHALL be matched trimmed and case-insensitively. Number and ID keys SHALL be matched numerically. No matching item SHALL cause the error `lookup-not-found`. More than one matching item SHALL cause the error `lookup-ambiguous`, stating the number of matches.

#### Scenario: Two items with the same title
- **WHEN** the lookup list contains two items titled `Alpha` and the value is `Alpha`
- **THEN** the record gets the error `lookup-ambiguous` stating 2 matches

### Requirement: Taxonomy value forms
A taxonomy value SHALL be a term GUID, a term label, or a term path with labels separated by `>`. Labels SHALL match the default label or any other label of a term, case-insensitively. Only terms in the field's term set, below its anchor term if one is set, SHALL be considered.

#### Scenario: Synonym label
- **WHEN** the term `Germany` has the additional label `Deutschland` and the value is `deutschland`
- **THEN** the field is written with the term `Germany`

#### Scenario: Term outside the anchor
- **WHEN** the field's anchor is `Europe` and the value names a term under `Asia`
- **THEN** the record gets the error `term-not-found`

### Requirement: Taxonomy ambiguity and availability
A label that matches terms at several positions SHALL cause the error `term-ambiguous`, listing the matching term paths. A deprecated term SHALL cause `term-deprecated`, and a term not available for tagging SHALL cause `term-not-available`.

#### Scenario: Same label twice
- **WHEN** `Berlin` exists under `Germany` and under `USA > New Hampshire`, and the value is `Berlin`
- **THEN** the record gets the error `term-ambiguous` listing both paths

#### Scenario: Path resolves the ambiguity
- **WHEN** the value is `Germany > Berlin`
- **THEN** the field is written with the term under `Germany`

### Requirement: Multi-value resolution
UserMulti, LookupMulti and TaxonomyFieldTypeMulti fields SHALL resolve each item separately. Every unresolved item SHALL be reported with its own issue. Single-value people, lookup and taxonomy fields SHALL reject several items with `multiple-values-not-allowed`.

#### Scenario: Two of three users resolve
- **WHEN** a UserMulti value lists three e-mail addresses and one does not exist
- **THEN** the record gets one `user-not-found` error for that address and is invalid

### Requirement: Resolution caching
Within one import run, each distinct value SHALL be resolved at most once per field, including values that could not be resolved.

#### Scenario: Repeated lookup value
- **WHEN** 500 records reference the same lookup value
- **THEN** SharePoint is queried for that value at most once

### Requirement: Personal data in issue messages
Resolver issue messages SHALL NOT contain the user identifier. The identifier SHALL be carried only in the issue's separate value attribute.

#### Scenario: User not found
- **WHEN** a user value does not resolve
- **THEN** the issue message reads like "user not found" and the identifier appears only in the issue value
