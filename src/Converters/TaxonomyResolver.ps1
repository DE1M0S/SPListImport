# Taxonomy resolver (field-resolvers D4): TaxonomyFieldType and
# TaxonomyFieldTypeMulti values.
#
# The field's term set is loaded once per run, with all labels and the
# deprecated / available-for-tagging flags, and filtered to the anchor term's
# subtree. A value is a term GUID, a label, or a path of labels separated by
# '>' (a character SharePoint forbids in labels). A path matches the end of a
# term's path, so 'Germany > Berlin' finds 'Europe > Germany > Berlin'.
# Labels match case-insensitively, default label or any other label. The
# written value is the term GUID. Terms are never created.

$script:TermPathSeparator = '>'

function ConvertTo-ImportTermLabelKey {
    # SharePoint stores '&' and '"' in labels as their full-width forms.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [string] $Label)
    if ($null -eq $Label) { return '' }
    $Label.Replace([char] 0xFF06, '&').Replace([char] 0xFF02, '"').Trim()
}

function Add-ImportTermRecord {
    # Flattens a term tree into plain term records with their chain of
    # ancestors (root first, the term itself last).
    param($Term, [object[]] $Parent, $Records)
    $labels = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $name = [string] (Get-ImportLoadedValue $Term 'Name')
    $null = $labels.Add((ConvertTo-ImportTermLabelKey $name))
    foreach ($label in @(Get-ImportLoadedValue $Term 'Labels')) {
        $text = Get-ImportLoadedValue $label 'Value'
        if ($text) { $null = $labels.Add((ConvertTo-ImportTermLabelKey $text)) }
    }
    $record = [pscustomobject]@{
        Id                    = ([guid] "$(Get-ImportLoadedValue $Term 'Id')").ToString()
        Name                  = $name
        Labels                = $labels
        IsDeprecated          = [bool] (Get-ImportLoadedValue $Term 'IsDeprecated')
        IsAvailableForTagging = [bool] ((Get-ImportLoadedValue $Term 'IsAvailableForTagging') -ne $false)
        Chain                 = $null
    }
    $record.Chain = @($Parent) + @($record)
    $Records.Add($record)
    foreach ($child in @(Get-ImportLoadedValue $Term 'Terms')) {
        if ($null -ne $child) { Add-ImportTermRecord -Term $child -Parent $record.Chain -Records $Records }
    }
}

function Get-ImportTermSetTerm {
    <#
    .SYNOPSIS
        Reads all terms of the field's term set (read-only cmdlets) as flat
        term records. Stops the run when the term set cannot be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings)
    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $name = $Field.InternalName
    $store = if ($Field.TermStoreId) { @{ TermStore = [guid] $Field.TermStoreId } } else { @{} }

    $group = $null
    try {
        foreach ($candidate in @(Get-PnPTermGroup -Includes TermSets @store @connection)) {
            $sets = @(Get-ImportLoadedValue $candidate 'TermSets')
            if ($sets | Where-Object { $null -ne $_ -and "$(Get-ImportLoadedValue $_ 'Id')" -eq $Field.TermSetId }) { $group = $candidate; break }
        }
    } catch {
        throw (New-ImportError -Name 'TermSetUnavailable' -Category PermissionDenied -TargetObject $name -InnerException $_.Exception `
                -Message "The term store for the managed metadata field '$name' cannot be read: $($_.Exception.Message)")
    }
    if (-not $Field.TermSetId -or -not $group) {
        throw (New-ImportError -Name 'TermSetUnavailable' -Category ObjectNotFound -TargetObject $name `
                -Message "The term set of the managed metadata field '$name' was not found in the term store.")
    }

    $records = [System.Collections.Generic.List[object]]::new()
    $terms = Get-PnPTerm -TermSet ([guid] $Field.TermSetId) -TermGroup ([guid] "$(Get-ImportLoadedValue $group 'Id')") -IncludeChildTerms -IncludeDeprecated `
        -Includes 'Labels', 'IsDeprecated', 'IsAvailableForTagging' @store @connection
    foreach ($term in @($terms)) {
        if ($null -ne $term) { Add-ImportTermRecord -Term $term -Parent @() -Records $records }
    }
    $records.ToArray()
}

function Get-ImportTermIndex {
    # The terms a field may use (anchor subtree), once per term set, anchor and run.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings)
    $dataName = "TermSet|$($Field.TermSetId)|$($Field.AnchorId)"
    $terms = Get-ImportResolverData -Settings $Settings -Name $dataName
    if ($null -ne $terms) { return , $terms }

    $terms = @(Get-ImportTermSetTerm -Field $Field -Settings $Settings)
    if ($Field.AnchorId) {
        $terms = @($terms | Where-Object { $_.Chain.Id -contains $Field.AnchorId })
    }
    Set-ImportResolverData -Settings $Settings -Name $dataName -Data $terms
    , $terms
}

function Test-ImportTermPath {
    # True when the labels match the end of the term's chain.
    param($Term, [string[]] $Segments)
    $chain = $Term.Chain
    if ($chain.Count -lt $Segments.Count) { return $false }
    $offset = $chain.Count - $Segments.Count
    for ($i = 0; $i -lt $Segments.Count; $i++) {
        if (-not $chain[$offset + $i].Labels.Contains($Segments[$i])) { return $false }
    }
    $true
}

function Resolve-ImportTaxonomyValue {
    # Resolver for TaxonomyFieldType and TaxonomyFieldTypeMulti (contract in ResolverCache.ps1).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object[]] $Values,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    $name = $Field.InternalName
    $terms = Get-ImportTermIndex -Field $Field -Settings $Settings

    foreach ($value in $Values) {
        $text = (ConvertTo-ImportInvariantText $value).Trim()
        $guid = [guid]::Empty
        $found = if ([guid]::TryParse($text, [ref] $guid)) {
            @($terms | Where-Object Id -EQ $guid.ToString())
        } else {
            $segments = @($text.Split($script:TermPathSeparator) | ForEach-Object { ConvertTo-ImportTermLabelKey $_ })
            if ($segments -contains '') { @() }
            else { @($terms | Where-Object { Test-ImportTermPath -Term $_ -Segments $segments }) }
        }
        $found = @($found | Sort-Object Id -Unique)

        if ($found.Count -eq 0) {
            New-ImportResolution -Code 'term-not-found' -Message "No term of the term set of the field '$name' matches the value."
        } elseif ($found.Count -gt 1) {
            $paths = @($found | ForEach-Object { ($_.Chain.Name) -join " $script:TermPathSeparator " } | Sort-Object)
            New-ImportResolution -Code 'term-ambiguous' `
                -Message ("The value for the field '$name' matches $($found.Count) terms: $($paths -join '; '). " +
                "Use a path such as 'Parent $script:TermPathSeparator Term' or the term ID.")
        } elseif ($found[0].IsDeprecated) {
            New-ImportResolution -Code 'term-deprecated' -Message "The term for the field '$name' is deprecated."
        } elseif (-not $found[0].IsAvailableForTagging) {
            New-ImportResolution -Code 'term-not-available' -Message "The term for the field '$name' is not available for tagging."
        } else {
            New-ImportResolution -Value $found[0].Id
        }
    }
}
