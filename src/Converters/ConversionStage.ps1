# Conversion stage. Implemented by add-value-converters and add-field-resolvers.

function ConvertTo-ImportValue {
    # Stage 4: convert source values by target field type.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    throw (New-ImportError -Name 'StageNotImplemented' -Category NotImplemented -TargetObject $Context.Options.listName `
            -Message 'Value conversion is not implemented yet (change add-value-converters).')
}
