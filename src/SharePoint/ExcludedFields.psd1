# Target fields the importer never writes (schema-discovery, design D6).
# The V1 minimum is fixed by the spec "Writable target fields"; additions
# need a spec change. Rules are checked in this order, and the first match
# gives the exclusion reason: read-only, hidden, system-field, computed-type.
@{
    # Internal names of system fields.
    SystemFields  = @('ID', 'Created', 'Modified', 'Author', 'Editor', 'ContentType')

    # TypeAsString values whose content SharePoint computes or manages.
    ComputedTypes = @('Computed', 'Calculated', 'Counter', 'File', 'Attachments', 'ContentTypeId', 'Guid')
}
