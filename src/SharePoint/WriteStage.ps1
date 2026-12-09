# Write stage. Implemented by add-dry-run-and-import-execution.
# Only called by the engine when -Execute was given and confirmed.

function Write-ImportRecord {
    # Stage 6: create one list item per Valid record (Created, Failed, Unknown).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.listName `
            -Message 'Writing list items is not implemented yet (change add-dry-run-and-import-execution).')
}
