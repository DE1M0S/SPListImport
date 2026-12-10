# Converter registry: SharePoint TypeAsString -> converter (value-conversion D1).
#
# The engine never switches on field types. It asks this registry for the
# converter of a field's type, so a new type is one converter plus one
# registration here. Resolvers (field-resolvers) register in the same
# registry with -RequiresConnection and a bulk -Resolver; their converter is
# ConvertTo-ImportResolvedFieldValue (contract in ResolverCache.ps1).
#
# Converter contract (design D1):
#   <converter> -Value <neutral, non-null> -Field <field descriptor> -Settings <conversion settings>
#     -> New-ImportConversionResult: { Value = <SharePoint-ready value or $null>; Issues = @(<issue>...) }
# Converters are pure: no SharePoint calls, no global state, and they never
# throw for bad data. The shared rules (null, single vs. multi value) are
# applied by ConvertTo-ImportFieldValue before a converter is called.

$script:ImportValueConverters = [System.Collections.Generic.Dictionary[string, object]]::new(
    [System.StringComparer]::OrdinalIgnoreCase)

function Register-ImportValueConverter {
    [CmdletBinding()]
    param(
        # TypeAsString, e.g. Text, Choice, TaxonomyFieldTypeMulti.
        [Parameter(Mandatory)] [string] $Type,

        # Converter command name or scriptblock.
        [Parameter(Mandatory)] [object] $Converter,

        # The converter needs a SharePoint connection (resolvers).
        [switch] $RequiresConnection,

        # Bulk resolver command name or scriptblock (resolvers only): called
        # once per field with the distinct values (field-resolvers D1).
        [object] $Resolver
    )
    $script:ImportValueConverters[$Type] = [pscustomobject]@{
        Type               = $Type
        Converter          = $Converter
        RequiresConnection = [bool] $RequiresConnection
        Resolver           = $Resolver
    }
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

function Get-ImportValueConverter {
    # The registry entry for a field type, or $null when the type is unsupported.
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyString()] [string] $Type)
    if (Test-ImportValueConverter -Type $Type) { $script:ImportValueConverters[$Type] } else { $null }
}

# Built-in converters (FR-05 rows that need no SharePoint lookup). The names
# are resolved when a converter runs, so the converter files may load later.
$script:BuiltInValueConverters = [ordered]@{
    Text        = 'ConvertTo-TextFieldValue'
    Note        = 'ConvertTo-TextFieldValue'
    Number      = 'ConvertTo-NumberFieldValue'
    Integer     = 'ConvertTo-NumberFieldValue'
    Currency    = 'ConvertTo-NumberFieldValue'
    Boolean     = 'ConvertTo-BooleanFieldValue'
    DateTime    = 'ConvertTo-DateTimeFieldValue'
    Choice      = 'ConvertTo-ChoiceFieldValue'
    MultiChoice = 'ConvertTo-ChoiceFieldValue'
    URL         = 'ConvertTo-UrlFieldValue'
}
foreach ($type in $script:BuiltInValueConverters.Keys) {
    Register-ImportValueConverter -Type $type -Converter $script:BuiltInValueConverters[$type]
}
Remove-Variable -Name type

# Built-in resolvers (field-resolvers): they read SharePoint.
$script:BuiltInValueResolvers = [ordered]@{
    User                   = 'Resolve-ImportUserValue'
    UserMulti              = 'Resolve-ImportUserValue'
    Lookup                 = 'Resolve-ImportLookupValue'
    LookupMulti            = 'Resolve-ImportLookupValue'
    TaxonomyFieldType      = 'Resolve-ImportTaxonomyValue'
    TaxonomyFieldTypeMulti = 'Resolve-ImportTaxonomyValue'
}
foreach ($type in $script:BuiltInValueResolvers.Keys) {
    Register-ImportValueConverter -Type $type -Converter 'ConvertTo-ImportResolvedFieldValue' -RequiresConnection `
        -Resolver $script:BuiltInValueResolvers[$type]
}
Remove-Variable -Name type
