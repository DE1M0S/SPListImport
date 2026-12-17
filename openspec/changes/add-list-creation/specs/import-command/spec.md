# Spec Delta

## ADDED Requirements

### Requirement: List creation in the stage order
When a missing list is to be created (`list-creation`), the planned schema SHALL take the place of the discovered schema in the stage order, and the list SHALL be created after validation has completed for all records and after confirmation, before the first item is written.

#### Scenario: List created after validation
- **WHEN** an executing run with `-CreateList` reads 500 records for a missing list
- **THEN** all 500 records have been validated against the planned schema before the list is created
