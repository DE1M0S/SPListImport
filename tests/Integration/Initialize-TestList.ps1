<#
.SYNOPSIS
    Creates the SharePoint test lists that the integration tests need.

.DESCRIPTION
    Test tooling, not part of the importer. Run it once against a dedicated
    test site, after Connect-PnPOnline (or pass -Connection). It creates what
    is missing and never changes or removes anything that exists:

    - the lookup target list (default "SPListImport Lookup Target") with the
      items Alpha and Beta;
    - the test list (default "SPListImport Schema Test") with every field in
      tests/Integration/README.md;
    - one seed item in the test list with an ItCode value.

    A field that exists with another type is reported as Mismatch and left
    alone: fix or delete it by hand, then run the script again. Output: one
    object per list, field and item, with Action Created, Exists, Mismatch
    or WhatIf. Supports -WhatIf.

.PARAMETER TermSetPath
    The term set for ItTaxonomy and ItTaxonomyMulti, as "Group|Term set"
    (for example "SPListImport|Countries"). It must exist in the term store.

.EXAMPLE
    Connect-PnPOnline -Url https://contoso.sharepoint.com/sites/splistimport-test -Interactive -ClientId <client ID>
    ./tests/Integration/Initialize-TestList.ps1 -TermSetPath 'SPListImport|Countries' -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string] $TermSetPath,
    [string] $ListTitle = 'SPListImport Schema Test',
    [string] $LookupListTitle = 'SPListImport Lookup Target',
    $Connection
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $Connection) {
    try {
        $Connection = Get-PnPConnection
    } catch {
        throw 'Not connected. Run Connect-PnPOnline to the test site first, or pass -Connection.'
    }
}
$pnp = @{ Connection = $Connection }

function ConvertTo-SetupResult([string] $Object, [string] $Name, [string] $Action, [string] $Detail = '') {
    [pscustomobject]@{ Object = $Object; Name = $Name; Action = $Action; Detail = $Detail }
}

function Get-OrNewList {
    # Returns @{ List; Result }. List is $null only under -WhatIf. Uses the
    # script's $PSCmdlet, so -WhatIf and -Confirm of the script apply.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '')]
    param([string] $Title)
    $list = Get-PnPList -Identity $Title @pnp
    if ($list) {
        if ("$($list.BaseTemplate)" -notin '100', 'GenericList') {
            throw "'$Title' exists but is not a custom list (template $($list.BaseTemplate)). Choose another title."
        }
        return @{ List = $list; Result = ConvertTo-SetupResult 'List' $Title 'Exists' }
    }
    if ($PSCmdlet.ShouldProcess($Title, 'Create custom list')) {
        $list = New-PnPList -Title $Title -Template GenericList @pnp
        return @{ List = $list; Result = ConvertTo-SetupResult 'List' $Title 'Created' }
    }
    @{ List = $null; Result = ConvertTo-SetupResult 'List' $Title 'WhatIf' }
}

function Get-FieldXml([string] $Name, [string] $Type, [string] $Attributes = '', [string] $Inner = '') {
    "<Field Type=`"$Type`" Name=`"$Name`" StaticName=`"$Name`" DisplayName=`"$Name`" $Attributes>$Inner</Field>"
}

# --- Lookup target list ---------------------------------------------------

$lookup = Get-OrNewList $LookupListTitle
$lookup.Result
if ($lookup.List) {
    $titles = @(Get-PnPListItem -List $LookupListTitle -Fields 'Title' -PageSize 500 @pnp | ForEach-Object { "$($_['Title'])" })
    foreach ($title in 'Alpha', 'Beta') {
        if ($titles -contains $title) {
            ConvertTo-SetupResult 'LookupItem' $title 'Exists'
        } elseif ($PSCmdlet.ShouldProcess("$LookupListTitle / $title", 'Add item')) {
            $null = Add-PnPListItem -List $LookupListTitle -Values @{ Title = $title } @pnp
            ConvertTo-SetupResult 'LookupItem' $title 'Created'
        } else {
            ConvertTo-SetupResult 'LookupItem' $title 'WhatIf'
        }
    }
}

# --- Test list and fields -------------------------------------------------

$target = Get-OrNewList $ListTitle
$target.Result

$lookupId = if ($lookup.List) { "{$($lookup.List.Id)}" } else { '{00000000-0000-0000-0000-000000000000}' }
$choices = { param($Values) '<CHOICES>' + (($Values | ForEach-Object { "<CHOICE>$_</CHOICE>" }) -join '') + '</CHOICES>' }

# Order matters: ItCalculated refers to ItNumber.
$fields = @(
    @{ Name = 'ItText'; Type = 'Text'; Xml = Get-FieldXml 'ItText' 'Text' 'Required="TRUE" MaxLength="120"' }
    @{ Name = 'ItNote'; Type = 'Note'; Xml = Get-FieldXml 'ItNote' 'Note' 'RichText="FALSE" NumLines="6"' }
    @{ Name = 'ItNumber'; Type = 'Number'; Xml = Get-FieldXml 'ItNumber' 'Number' 'Min="0" Max="100"' }
    @{ Name = 'ItCurrency'; Type = 'Currency'; Xml = Get-FieldXml 'ItCurrency' 'Currency' 'LCID="1033"' }
    @{ Name = 'ItBoolean'; Type = 'Boolean'; Xml = Get-FieldXml 'ItBoolean' 'Boolean' '' '<Default>0</Default>' }
    @{ Name = 'ItDate'; Type = 'DateTime'; Xml = Get-FieldXml 'ItDate' 'DateTime' 'Format="DateOnly"' }
    @{ Name = 'ItChoice'; Type = 'Choice'; Xml = Get-FieldXml 'ItChoice' 'Choice' 'FillInChoice="FALSE" Format="Dropdown"' (& $choices 'Open', 'Closed') }
    @{ Name = 'ItMultiChoice'; Type = 'MultiChoice'; Xml = Get-FieldXml 'ItMultiChoice' 'MultiChoice' 'FillInChoice="FALSE"' (& $choices 'A', 'B', 'C') }
    @{ Name = 'ItUser'; Type = 'User'; Xml = Get-FieldXml 'ItUser' 'User' 'UserSelectionMode="PeopleOnly" List="UserInfo" ShowField="ImnName"' }
    @{ Name = 'ItUserMulti'; Type = 'UserMulti'; Xml = Get-FieldXml 'ItUserMulti' 'UserMulti' 'Mult="TRUE" UserSelectionMode="PeopleAndGroups" List="UserInfo" ShowField="ImnName"' }
    @{ Name = 'ItLookup'; Type = 'Lookup'; Xml = Get-FieldXml 'ItLookup' 'Lookup' "List=`"$lookupId`" ShowField=`"Title`"" }
    @{ Name = 'ItLookupMulti'; Type = 'LookupMulti'; Xml = Get-FieldXml 'ItLookupMulti' 'LookupMulti' "Mult=`"TRUE`" List=`"$lookupId`" ShowField=`"Title`"" }
    @{ Name = 'ItUrl'; Type = 'URL'; Xml = Get-FieldXml 'ItUrl' 'URL' 'Format="Hyperlink"' }
    @{ Name = 'ItTaxonomy'; Type = 'TaxonomyFieldType'; Taxonomy = $true; Multi = $false }
    @{ Name = 'ItTaxonomyMulti'; Type = 'TaxonomyFieldTypeMulti'; Taxonomy = $true; Multi = $true }
    @{ Name = 'ItCalculated'; Type = 'Calculated'; Xml = Get-FieldXml 'ItCalculated' 'Calculated' 'ResultType="Number"' '<Formula>=ItNumber*2</Formula><FieldRefs><FieldRef Name="ItNumber" /></FieldRefs>' }
    @{ Name = 'ItCode'; Type = 'Text'; Xml = Get-FieldXml 'ItCode' 'Text' 'MaxLength="255" EnforceUniqueValues="TRUE" Indexed="TRUE"' }
)

$existing = @{}
if ($target.List) {
    foreach ($field in @(Get-PnPField -List $ListTitle @pnp)) { $existing["$($field.InternalName)"] = $field }
}

foreach ($definition in $fields) {
    $name = $definition.Name
    if ($existing.ContainsKey($name)) {
        $actual = "$($existing[$name].TypeAsString)"
        if ($actual -eq $definition.Type) {
            ConvertTo-SetupResult 'Field' $name 'Exists'
        } else {
            Write-Warning "Field '$name' exists as $actual, expected $($definition.Type). Left unchanged; fix it by hand."
            ConvertTo-SetupResult 'Field' $name 'Mismatch' "is $actual, expected $($definition.Type)"
        }
        continue
    }
    if (-not $target.List -or -not $PSCmdlet.ShouldProcess("$ListTitle / $name", "Add $($definition.Type) field")) {
        ConvertTo-SetupResult 'Field' $name 'WhatIf'
        continue
    }
    if ($definition.ContainsKey('Taxonomy')) {
        $null = Add-PnPTaxonomyField -List $ListTitle -DisplayName $name -InternalName $name -TermSetPath $TermSetPath `
            -MultiValue:$definition.Multi @pnp
    } else {
        $null = Add-PnPFieldFromXml -List $ListTitle -FieldXml $definition.Xml @pnp
    }
    ConvertTo-SetupResult 'Field' $name 'Created'
}

# --- Seed item with an ItCode value ---------------------------------------

$seedCode = 'IT-SEED-001'
$hasCode = $false
if ($target.List -and $existing.ContainsKey('ItCode')) {
    $hasCode = [bool] @(Get-PnPListItem -List $ListTitle -Fields 'ItCode' -PageSize 500 @pnp |
            Where-Object { "$($_['ItCode'])" -ne '' }).Count
}
if ($hasCode) {
    ConvertTo-SetupResult 'Item' 'ItCode seed' 'Exists'
} elseif ($target.List -and $PSCmdlet.ShouldProcess("$ListTitle / $seedCode", 'Add seed item')) {
    $null = Add-PnPListItem -List $ListTitle -Values @{ Title = 'it-seed'; ItText = 'it-seed'; ItCode = $seedCode } @pnp
    ConvertTo-SetupResult 'Item' 'ItCode seed' 'Created'
} else {
    ConvertTo-SetupResult 'Item' 'ItCode seed' 'WhatIf'
}
