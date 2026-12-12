# Spec Delta

## ADDED Requirements

### Requirement: Report retention options
`options` MAY contain `reportRetentionDays` and `reportRetentionRuns`, each an integer of at least 1, in every profile version. Without them, no report files are removed. A value given on the command line SHALL override the profile's value.

#### Scenario: Retention from the profile
- **WHEN** a profile contains `"options": {"reportRetentionDays": 90}` and the command line sets no retention
- **THEN** at the end of the run, runs that started more than 90 days earlier are removed from the report directory

#### Scenario: Zero in a profile
- **WHEN** a profile contains `"options": {"reportRetentionRuns": 0}`
- **THEN** loading fails and the error points to `/options/reportRetentionRuns`
