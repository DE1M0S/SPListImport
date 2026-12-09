# Converter registry: SharePoint TypeAsString -> converter command.
#
# Minimal version from add-sharepoint-connection-and-schema-discovery, which
# needs only "is there a converter for this type?" (schema-discovery D7).
# add-value-converters adds the converters themselves and the conversion
# contract (its design D1) on top of this registry.

$script:ImportValueConverters = [System.Collections.Generic.Dictionary[string, object]]::new(
    [System.StringComparer]::OrdinalIgnoreCase)

function Register-ImportValueConverter {
    [CmdletBinding()]
    param(
        # TypeAsString, e.g. Text, Choice, TaxonomyFieldTypeMulti.
        [Parameter(Mandatory)] [string] $Type,

        # Converter command name or scriptblock.
        [Parameter(Mandatory)] [object] $Converter
    )
    $script:ImportValueConverters[$Type] = $Converter
}

function Unregister-ImportValueConverter {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Type)
    $null = $script:ImportValueConverters.Remove($Type)
}

function Test-ImportValueConverter {
    # True when a converter is registered for the field type.
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] [AllowEmptyString()] [string] $Type)
    [bool] ($Type -and $script:ImportValueConverters.ContainsKey($Type))
}
