# Mapping stage. Implemented by add-column-mapping.

function Invoke-ImportMapping {
    # Stage 3: map source fields to target fields.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.listName `
            -Message 'Column mapping is not implemented yet (change add-column-mapping).')
}
