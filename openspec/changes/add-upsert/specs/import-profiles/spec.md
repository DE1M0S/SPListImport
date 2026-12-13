# Spec Delta

## ADDED Requirements

### Requirement: Write mode options
`options` MAY contain `writeMode` (`insert`, `update` or `upsert`, default `insert`) and `keyFields` (a non-empty list of distinct target field internal names, default none), in every profile version. A value given on the command line SHALL override the profile's value.

#### Scenario: Upsert profile
- **WHEN** a profile contains `"options": {"writeMode": "upsert", "keyFields": ["Code"]}`
- **THEN** it is valid and the import runs in `upsert` mode with key field `Code`

#### Scenario: Unknown write mode
- **WHEN** a profile contains `"options": {"writeMode": "sync"}`
- **THEN** loading fails and the error points to `/options/writeMode`

#### Scenario: Empty key field list
- **WHEN** a profile contains `"options": {"keyFields": []}`
- **THEN** loading fails and the error points to `/options/keyFields`
