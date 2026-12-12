# Spec Delta

## ADDED Requirements

### Requirement: Configurable similarity threshold
The similarity threshold for suggestions SHALL be configurable as an integer percentage from 50 to 100, with default 75. A target SHALL be suggested only if its similarity, in percent, is at or above the threshold. A value outside the range SHALL fail before any connection to SharePoint is made, and the error SHALL name the allowed range.

#### Scenario: Default threshold
- **WHEN** no threshold is set and a target is 76 % similar to an unmapped source field
- **THEN** the target is suggested

#### Scenario: Stricter threshold
- **WHEN** the threshold is set to 90 and a target is 76 % similar to an unmapped source field
- **THEN** the target is not suggested

#### Scenario: Looser threshold
- **WHEN** the threshold is set to 60 and a target is 65 % similar to an unmapped source field
- **THEN** the target is suggested

#### Scenario: Threshold out of range
- **WHEN** the threshold is set to 30
- **THEN** the import fails before connecting to SharePoint and the error states that the threshold must be from 50 to 100
