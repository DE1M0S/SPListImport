# Spec Delta

## ADDED Requirements

### Requirement: Field paths in hierarchical sources
A hierarchical source (JSON, XML) SHALL name a field that lies below the record by its path: the names from the record down to the value, joined by `.`. An attribute name keeps its `@` prefix at every level. The path SHALL be the field's name everywhere a source field name is used, including the mapping, import profiles and reports.

#### Scenario: JSON path
- **WHEN** a JSON record is `{"title":"Alpha","owner":{"mail":"adele@contoso.example.com"}}`
- **THEN** the record has the fields `title` and `owner.mail`, and `owner.mail` is `adele@contoso.example.com`

#### Scenario: XML path with an attribute
- **WHEN** an XML record is `<project><owner id="U-1"><mail>adele@contoso.example.com</mail></owner></project>`
- **THEN** the record has the fields `owner.@id` = `U-1` and `owner.mail` = `adele@contoso.example.com`

#### Scenario: Path used in a manual mapping
- **WHEN** the user maps `-Mapping @{ 'owner.mail' = 'OwnerMail' }` for a JSON source with that nested value
- **THEN** the value of `owner.mail` is converted for and written to the field `OwnerMail`

### Requirement: Field paths are unique like field names
Path names SHALL follow the rule "Field names are unique per source". A path that equals another field name, compared case-insensitively, SHALL stop the read before any record is delivered and name both, also when the other name is a literal name that contains a dot.

#### Scenario: Literal name collides with a path
- **WHEN** one JSON record has the property `"owner.mail"` and another has `"owner": {"mail": "..."}`
- **THEN** reading fails before any record is delivered, and the error names both `owner.mail` fields
