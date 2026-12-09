# Validation stage. Implemented by add-record-validation.

function Test-ImportRecord {
    # Stage 5: validate every record and set its status (Empty, Invalid, Valid).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.listName `
            -Message 'Record validation is not implemented yet (change add-record-validation).')
}
