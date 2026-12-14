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

function Format-ImportTermStoreException {
    # One line for a run error: the innermost exception's type and message.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [System.Exception] $Exception)
    $base = $Exception.GetBaseException()
    "$($base.GetType().Name): $($base.Message)"
}

function Get-ImportTermSetGroupId {
    <#
    .SYNOPSIS
        Direct lookup (CSOM): the term set by its ID in the field's term
        store (the default site collection term store when the field names
        none). Returns the ID of the term set's group, or $null when the term
        store has no such term set. Throws when the term store cannot be read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] [hashtable] $Connection)
    $session = Get-PnPTaxonomySession @Connection
    $context = $session.Context
    $termStore = if ($Field.TermStoreId) { $session.TermStores.GetById([guid] $Field.TermStoreId) } else { $session.GetDefaultSiteCollectionTermStore() }
    $termSet = $termStore.GetTermSet([guid] $Field.TermSetId)
    $context.Load($termSet)
    $context.ExecuteQuery()
    if ($termSet.ServerObjectIsNull) { return $null }
    $group = $termSet.Group
    $context.Load($group)
    $context.ExecuteQuery()
    [guid] "$($group.Id)"
}

function Find-ImportTermSetGroupId {
    <#
    .SYNOPSIS
        Fallback: searches the term groups one at a time for the term set. A
        group whose term sets cannot be read is skipped and noted in
        -Problem, so one broken group does not hide the term set. Returns the
        group ID or $null. Throws when the groups cannot be listed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] [hashtable] $Store,
        [Parameter(Mandatory)] [hashtable] $Connection,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [System.Collections.Generic.List[string]] $Problem
    )
    $name = $Field.InternalName
    $groups = @(Get-PnPTermGroup @Store @Connection | Where-Object { $null -ne $_ })
    Write-Verbose "Managed metadata field '$name': $($groups.Count) term group(s) to search."
    foreach ($group in $groups) {
        $groupId = "$(Get-ImportLoadedValue $group 'Id')"
        $groupName = Get-ImportLoadedValue $group 'Name'
        try {
            $sets = @(Get-PnPTermSet -TermGroup ([guid] $groupId) @Store @Connection)
        } catch {
            $Problem.Add("the term sets of the group '$groupName' ($groupId) cannot be read: $(Format-ImportTermStoreException $_.Exception)")
            Write-Verbose "Managed metadata field '$name': term group '$groupName' ($groupId) skipped: $($_.Exception.ToString())"
            continue
        }
        if ($sets | Where-Object { $null -ne $_ -and "$(Get-ImportLoadedValue $_ 'Id')" -eq $Field.TermSetId }) {
            Write-Verbose "Managed metadata field '$name': term set found in the group '$groupName' ($groupId)."
            return [guid] $groupId
        }
    }
    $null
}

function Get-ImportTermSetTerm {
    <#
    .SYNOPSIS
        Reads all terms of the field's term set (read-only cmdlets) as flat
        term records. Stops the run when the term set cannot be read; the
        error names every lookup step that failed, and -Verbose shows the
        full exceptions.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings)
    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $name = $Field.InternalName
    $store = if ($Field.TermStoreId) { @{ TermStore = [guid] $Field.TermStoreId } } else { @{} }
    $where = "term store $(if ($Field.TermStoreId) { $Field.TermStoreId } else { '(default)' }), term set $(if ($Field.TermSetId) { $Field.TermSetId } else { '(none)' })"
    if (-not $Field.TermSetId) {
        throw (New-ImportError -Name 'TermSetUnavailable' -Category ObjectNotFound -TargetObject $name `
                -Message "The managed metadata field '$name' names no term set.")
    }

    $problems = [System.Collections.Generic.List[string]]::new()
    $failed = $false
    $groupId = $null
    Write-Verbose "Managed metadata field '$name': looking up the term set by ID ($where)."
    try {
        $groupId = Get-ImportTermSetGroupId -Field $Field -Connection $connection
        if (-not $groupId) { $problems.Add('the direct lookup by ID found no such term set') }
    } catch {
        $failed = $true
        $problems.Add("the direct lookup by ID failed: $(Format-ImportTermStoreException $_.Exception)")
        Write-Verbose "Managed metadata field '$name': direct lookup failed: $($_.Exception.ToString())"
    }
    if (-not $groupId) {
        Write-Verbose "Managed metadata field '$name': searching the term groups."
        $before = $problems.Count
        try {
            $groupId = Find-ImportTermSetGroupId -Field $Field -Store $store -Connection $connection -Problem $problems
            if ($problems.Count -gt $before) { $failed = $true }
            if (-not $groupId) { $problems.Add('no readable term group contains the term set') }
        } catch {
            $failed = $true
            $problems.Add("listing the term groups failed: $(Format-ImportTermStoreException $_.Exception)")
            Write-Verbose "Managed metadata field '$name': listing the term groups failed: $($_.Exception.ToString())"
        }
    }
    if (-not $groupId) {
        $message = if ($failed) {
            "The term set of the managed metadata field '$name' cannot be read ($where): $($problems -join '; '). Run with -Verbose for the full exceptions."
        } else {
            "The term set of the managed metadata field '$name' was not found in the term store ($where)."
        }
        $category = if ($failed) { 'ReadError' } else { 'ObjectNotFound' }
        throw (New-ImportError -Name 'TermSetUnavailable' -Category $category -TargetObject $name -Message $message)
    }

    Write-Verbose "Managed metadata field '$name': loading the terms of the term set."
    try {
        $terms = Get-PnPTerm -TermSet ([guid] $Field.TermSetId) -TermGroup $groupId -IncludeChildTerms -IncludeDeprecated `
            -Includes 'Labels', 'IsDeprecated', 'IsAvailableForTagging' @store @connection
    } catch {
        Write-Verbose "Managed metadata field '$name': loading the terms failed: $($_.Exception.ToString())"
        throw (New-ImportError -Name 'TermSetUnavailable' -Category ReadError -TargetObject $name -InnerException $_.Exception `
                -Message "The terms of the managed metadata field '$name' cannot be read ($where, term group $groupId): $(Format-ImportTermStoreException $_.Exception). Run with -Verbose for the full exception.")
    }
    $records = [System.Collections.Generic.List[object]]::new()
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
