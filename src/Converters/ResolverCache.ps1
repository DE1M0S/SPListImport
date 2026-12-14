# Resolver cache and two-phase resolution (field-resolvers D1).
#
# Resolvers turn user, lookup and term values into the identifiers SharePoint
# stores. They read SharePoint, so they run in bulk: the conversion stage
# first collects the distinct values per resolver field over all records and
# resolves them in one call per field (phase 1), then converts every record,
# which only reads the cache (phase 2).
#
# Resolver contract (registered with Register-ImportValueConverter -Resolver):
#   <resolver> -Values <distinct non-null items> -Field <descriptor> -Settings <conversion settings>
#     -> one resolution per item, in order: New-ImportResolution
# A resolver may throw a run error (New-ImportError) when the field itself
# cannot be resolved against (for example an unusable lookup key field).
#
# The cache lives in the conversion settings, so it lasts one import run and
# is never persisted: user, lookup and term data can change between runs.

function New-ImportResolverCache {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param()
    [pscustomobject]@{
        PSTypeName = 'SPListImport.ResolverCache'
        # '<field internal name>|<value key>' -> resolution (hits and misses)
        Entries    = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        # Data loaded once per run: site users, groups, lookup indexes, term sets
        Data       = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    }
}

function New-ImportResolution {
    # One resolved item: the SharePoint value (or $null) and at most one issue
    # template. The issue gets its field and offending value when a record
    # uses the resolution (ConvertTo-ImportResolvedFieldValue).
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    param(
        [AllowNull()] $Value,
        [ValidateSet('Error', 'Warning')] [string] $Severity = 'Error',
        [string] $Code,
        [string] $Message,
        # How the value was matched, when it matters for the report (for
        # example 'DisplayName'); kept with the resolution in the cache.
        [string] $MatchedBy
    )
    $issue = if ($Code) { [pscustomobject]@{ Severity = $Severity; Code = $Code; Message = $Message } } else { $null }
    [pscustomobject]@{ Value = $Value; Issue = $issue; MatchedBy = $(if ($MatchedBy) { $MatchedBy } else { $null }) }
}

function Get-ImportResolverKey {
    # Cache key of an item: the field plus the trimmed invariant text.
    # Matching in the cache is case-insensitive, like every resolver.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Value)
    "$($Field.InternalName)|$((ConvertTo-ImportInvariantText $Value).Trim())"
}

function Get-ImportResolverData {
    # Data a resolver loaded earlier in this run, or $null.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Settings, [Parameter(Mandatory)] [string] $Name)
    $data = $null
    if ($Settings.Cache.Data.TryGetValue($Name, [ref] $data)) { return , $data }
    $null
}

function Set-ImportResolverData {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes the in-memory run cache only.')]
    param([Parameter(Mandatory)] $Settings, [Parameter(Mandatory)] [string] $Name, [AllowNull()] $Data)
    $Settings.Cache.Data[$Name] = $Data
}

function Get-ImportResolverConnectionArgument {
    # Splat for the PnP cmdlets: the run's connection, or none (current connection).
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)] $Settings)
    if ($Settings.Connection) { @{ Connection = $Settings.Connection } } else { @{} }
}

function Get-ImportLoadedValue {
    # Reads a property of a SharePoint client object. CSOM throws when a
    # property was not loaded; that counts as "no value".
    [CmdletBinding()]
    param([AllowNull()] $InputObject, [Parameter(Mandatory)] [string] $Name)
    try { Get-ObjectPropertyValue $InputObject $Name } catch { $null }
}

function Invoke-ImportResolution {
    <#
    .SYNOPSIS
        Resolves items through the run cache. Items whose key is not cached
        yet go to the resolver in one call; the results, misses included,
        are cached. Returns one resolution per input item.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Items,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings,
        [Parameter(Mandatory)] [object] $Resolver
    )
    $entries = $Settings.Cache.Entries
    $keys = @(foreach ($item in $Items) { Get-ImportResolverKey -Field $Field -Value $item })

    $pending = [System.Collections.Generic.List[object]]::new()
    $pendingKeys = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($entries.ContainsKey($keys[$i]) -or -not $seen.Add($keys[$i])) { continue }
        $pending.Add($Items[$i])
        $pendingKeys.Add($keys[$i])
    }
    if ($pending.Count -gt 0) {
        $resolutions = @(& $Resolver -Values $pending.ToArray() -Field $Field -Settings $Settings)
        if ($resolutions.Count -ne $pending.Count) {
            throw "Resolver for '$($Field.Type)' returned $($resolutions.Count) results for $($pending.Count) values."
        }
        for ($i = 0; $i -lt $pending.Count; $i++) { $entries[$pendingKeys[$i]] = $resolutions[$i] }
    }
    foreach ($key in $keys) { $entries[$key] }
}

function ConvertTo-ImportResolvedFieldValue {
    <#
    .SYNOPSIS
        The converter of every resolver field type. The shared rules of
        ConvertTo-ImportFieldValue have run already: a multi-value field gets
        its items, a single-value field one scalar. Each item is resolved
        through the cache with the resolver registered for the field type,
        and each unresolved item gets its own issue. A field with an error
        gets no value; the record is invalid anyway.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Value,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    $entry = Get-ImportValueConverter -Type $Field.Type
    $items = @($Value)
    $resolutions = @(Invoke-ImportResolution -Items $items -Field $Field -Settings $Settings -Resolver $entry.Resolver)

    $values = [System.Collections.Generic.List[object]]::new()
    $issues = [System.Collections.Generic.List[object]]::new()
    $byDisplayName = [System.Collections.Generic.List[string]]::new()
    $hasError = $false
    for ($i = 0; $i -lt $items.Count; $i++) {
        $resolution = $resolutions[$i]
        if ((Get-ObjectPropertyValue $resolution 'MatchedBy') -eq 'DisplayName') {
            $byDisplayName.Add((Get-ImportResolverKey -Field $Field -Value $items[$i]))
        }
        if ($resolution.Issue) {
            $issues.Add((New-ImportConversionIssue -Severity $resolution.Issue.Severity -Code $resolution.Issue.Code `
                        -Field $Field -Message $resolution.Issue.Message -Value $items[$i]))
            if ($resolution.Issue.Severity -eq 'Error') { $hasError = $true }
        }
        if ($null -ne $resolution.Value) { $values.Add($resolution.Value) }
    }

    $result = if ($hasError -or $values.Count -eq 0) { $null }
    elseif (Test-ImportMultiValueField -Field $Field) { , $values.ToArray() }
    else { $values[0] }
    New-ImportConversionResult -Value $result -Issues $issues.ToArray() -DisplayNameMatches $byDisplayName.ToArray()
}

function Initialize-ImportResolution {
    <#
    .SYNOPSIS
        Phase 1 of design D1: collects the distinct items of every resolver
        field over all records and resolves them in one call per field, so
        that the per-record conversion only reads the cache.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets,
        [Parameter(Mandatory)] $Settings
    )
    foreach ($target in $Targets) {
        $entry = Get-ImportValueConverter -Type $target.Field.Type
        if (-not $entry -or -not $entry.Resolver) { continue }
        $isMulti = Test-ImportMultiValueField -Field $target.Field
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($record in $Records) {
            if ($record.Status -eq 'Empty' -or -not $record.Fields.Contains($target.SourceField)) { continue }
            $value = $record.Fields[$target.SourceField]
            if ($value -is [System.Management.Automation.PSObject]) { $value = $value.PSObject.BaseObject }
            $value = ConvertFrom-ImportExportNotation -Value $value -Field $target.Field -Settings $Settings
            if ($null -eq $value) { continue }
            if ($isMulti) {
                foreach ($item in (Get-ImportValueItem -Value $value -Field $target.Field -Settings $Settings).Items) { $items.Add($item) }
            } elseif ($value -is [System.Collections.IList]) {
                if ($value.Count -eq 1 -and $null -ne $value[0]) { $items.Add($value[0]) }
            } else {
                $items.Add($value)
            }
        }
        if ($items.Count -gt 0) {
            $null = Invoke-ImportResolution -Items $items.ToArray() -Field $target.Field -Settings $Settings -Resolver $entry.Resolver
        }
    }
}
