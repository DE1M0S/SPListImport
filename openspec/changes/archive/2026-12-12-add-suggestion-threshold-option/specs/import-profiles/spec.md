# Spec Delta

## ADDED Requirements

### Requirement: Suggestion threshold option
`options` MAY contain `suggestionThreshold`, an integer from 50 to 100, in every profile version. Without it, the default of 75 applies. A value given on the command line SHALL override the profile's value.

#### Scenario: Threshold from the profile
- **WHEN** a profile contains `"options": {"suggestionThreshold": 85}` and the command line sets no threshold
- **THEN** the import uses a suggestion threshold of 85

#### Scenario: Threshold out of range in a profile
- **WHEN** a profile contains `"options": {"suggestionThreshold": 101}`
- **THEN** loading fails and the error points to `/options/suggestionThreshold`
