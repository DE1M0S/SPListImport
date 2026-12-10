# Lookup resolver (field-resolvers D3): Lookup and LookupMulti values.
#
# A value is matched against one key field of the lookup list: the field
# named for the target field in lookupKeyFields, or the lookup field's own
# display field. Text keys match trimmed and case-insensitively, number and
# ID keys numerically. The written value is the lookup item's ID.
#
# Lookup lists with up to $LookupPrefetchLimit items are loaded once (ID and
# key only) and matched in memory. Larger lists are queried with CAML <In>
# batches for the distinct values only; their key field should be indexed.

$script:LookupKeyFieldTypes = @('Text', 'Number', 'Integer', 'Choice', 'Counter')
$script:LookupNumericKeyTypes = @('Number', 'Integer', 'Counter')
$script:LookupPrefetchLimit = 5000
$script:LookupQueryBatchSize = 500

function ConvertTo-ImportLookupKey {
    # The match key of a source value or an item value: trimmed text, or the
    # invariant text of the number for numeric keys ($null if not a number).
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value, [Parameter(Mandatory)] [string] $KeyType, [System.Globalization.CultureInfo] $Culture)
    if ($null -eq $Value) { return $null }
    if ($KeyType -notin $script:LookupNumericKeyTypes) { return (ConvertTo-ImportInvariantText $Value).Trim() }

    $number = $null
    if ($Value -is [decimal] -or $Value -is [double] -or $Value -is [int] -or $Value -is [long]) {
        $number = [decimal] $Value
    } elseif ($Value -is [string]) {
        $invariant = [System.Globalization.CultureInfo]::InvariantCulture
        $number = ConvertFrom-ImportNumberText -Text $Value -Culture $(if ($Culture) { $Culture } else { $invariant })
        if ($null -eq $number -and $Culture -and $Culture -ne $invariant) {
            $number = ConvertFrom-ImportNumberText -Text $Value -Culture $invariant
        }
    }
    if ($null -eq $number) { return $null }
    ConvertTo-ImportInvariantText $number
}

function Add-ImportLookupIndexEntry {
    param($Index, $Source, $Item)
    $id = [int] (Get-ImportLoadedValue $Item 'Id')
    $raw = if ($Source.KeyType -eq 'Counter') { $id } else { (Get-ImportLoadedValue $Item 'FieldValues')[$Source.KeyName] }
    $key = ConvertTo-ImportLookupKey -Value $raw -KeyType $Source.KeyType
    if ($null -eq $key) { return }
    $ids = $null
    if (-not $Index.TryGetValue($key, [ref] $ids)) {
        $ids = [System.Collections.Generic.List[int]]::new()
        $Index[$key] = $ids
    }
    if (-not $ids.Contains($id)) { $ids.Add($id) }
}

function Get-ImportLookupSource {
    <#
    .SYNOPSIS
        The lookup list and key field of a lookup field, once per field and
        run. Lists up to the prefetch limit are loaded into Index. Stops the
        run when the key field is missing or of an unsupported type.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [Parameter(Mandatory)] $Settings)
    $dataName = "Lookup|$($Field.InternalName)"
    $source = Get-ImportResolverData -Settings $Settings -Name $dataName
    if ($null -ne $source) { return $source }

    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $name = $Field.InternalName
    $configured = Get-ObjectPropertyValue $Settings.LookupKeyFields $name
    $keyName = if ($configured) { $configured } elseif ($Field.LookupField) { $Field.LookupField } else { 'Title' }
    $origin = if ($configured) { "lookupKeyFields maps it to '$keyName'" } else { "its display field is '$keyName'" }

    $list = $null
    if ($Field.LookupList) {
        try { $list = Get-PnPList -Identity ([guid] $Field.LookupList) @connection } catch { $list = $null }
    }
    if (-not $list) {
        throw (New-ImportError -Name 'LookupListNotFound' -Category ObjectNotFound -TargetObject $name `
                -Message ("The lookup list of the field '$name' was not found in this site. Lookups into lists of " +
                'other sites are not supported.'))
    }

    $listId = [guid] "$(Get-ImportLoadedValue $list 'Id')"
    $keyField = $null
    try { $keyField = Get-PnPField -List $listId -Identity $keyName @connection } catch { $keyField = $null }
    $keyType = Get-ImportLoadedValue $keyField 'TypeAsString'
    if (-not $keyField -or $keyType -notin $script:LookupKeyFieldTypes) {
        $reason = if (-not $keyField) { 'does not exist in the lookup list' } else { "has the type $keyType" }
        throw (New-ImportError -Name 'LookupKeyFieldInvalid' -Category InvalidArgument -TargetObject $name `
                -Message ("The lookup field '$name' cannot be resolved: $origin, which $reason. A lookup key field " +
                "must be of type $($script:LookupKeyFieldTypes -join ', ') (ID). Set options.lookupKeyFields for '$name'."))
    }

    $itemCount = [int] (Get-ImportLoadedValue $list 'ItemCount')
    $source = [pscustomobject]@{
        ListId    = $listId
        KeyName   = [string] (Get-ImportLoadedValue $keyField 'InternalName')
        KeyType   = $keyType
        Indexed   = [bool] (Get-ImportLoadedValue $keyField 'Indexed') -or $keyType -eq 'Counter'
        ItemCount = $itemCount
        Index     = $null
    }

    if ($itemCount -le $script:LookupPrefetchLimit) {
        $index = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($item in @(Get-PnPListItem -List $source.ListId -Fields 'ID', $source.KeyName -PageSize 2000 @connection)) {
            Add-ImportLookupIndexEntry -Index $index -Source $source -Item $item
        }
        $source.Index = $index
    } elseif (-not $source.Indexed) {
        Write-Warning ("The lookup list of the field '$name' has $itemCount items, more than $($script:LookupPrefetchLimit), " +
            "and its key field '$($source.KeyName)' is not indexed. SharePoint may refuse the lookup queries; index the key field.")
    }
    Set-ImportResolverData -Settings $Settings -Name $dataName -Data $source
    $source
}

function Get-ImportLookupQueryIndex {
    # Large lists: CAML <In> queries for the given keys, in batches.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Source, [Parameter(Mandatory)] [string[]] $Keys, [Parameter(Mandatory)] $Settings)
    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $index = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $valueType = if ($Source.KeyType -eq 'Choice') { 'Text' } else { $Source.KeyType }
    $keyField = [System.Security.SecurityElement]::Escape($Source.KeyName)
    for ($start = 0; $start -lt $Keys.Count; $start += $script:LookupQueryBatchSize) {
        $batch = $Keys[$start..([Math]::Min($start + $script:LookupQueryBatchSize, $Keys.Count) - 1)]
        $values = ($batch | ForEach-Object { "<Value Type='$valueType'>$([System.Security.SecurityElement]::Escape($_))</Value>" }) -join ''
        $query = "<View><ViewFields><FieldRef Name='ID'/><FieldRef Name='$keyField'/></ViewFields>" +
        "<Query><Where><In><FieldRef Name='$keyField'/><Values>$values</Values></In></Where></Query></View>"
        foreach ($item in @(Get-PnPListItem -List $Source.ListId -Query $query -PageSize 2000 @connection)) {
            Add-ImportLookupIndexEntry -Index $index -Source $Source -Item $item
        }
    }
    , $index
}

function Resolve-ImportLookupValue {
    # Resolver for Lookup and LookupMulti (contract in ResolverCache.ps1).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object[]] $Values,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    $name = $Field.InternalName
    $source = Get-ImportLookupSource -Field $Field -Settings $Settings
    $keys = @(foreach ($value in $Values) { ConvertTo-ImportLookupKey -Value $value -KeyType $source.KeyType -Culture $Settings.Culture })

    $index = $source.Index
    if ($null -eq $index) {
        $queryKeys = @($keys | Where-Object { $null -ne $_ } | Select-Object -Unique)
        $index = [System.Collections.Generic.Dictionary[string, object]]::new()
        if ($queryKeys.Count -gt 0) { $index = Get-ImportLookupQueryIndex -Source $source -Keys $queryKeys -Settings $Settings }
    }

    foreach ($key in $keys) {
        $ids = $null
        if ($null -eq $key) {
            New-ImportResolution -Code 'lookup-not-found' `
                -Message "The value for the lookup field '$name' is not a number, but its key field '$($source.KeyName)' is numeric."
        } elseif (-not $index.TryGetValue($key, [ref] $ids) -or $ids.Count -eq 0) {
            New-ImportResolution -Code 'lookup-not-found' `
                -Message "No item of the lookup list of '$name' has this value in '$($source.KeyName)'."
        } elseif ($ids.Count -gt 1) {
            New-ImportResolution -Code 'lookup-ambiguous' `
                -Message "The value for the lookup field '$name' matches $($ids.Count) items of the lookup list in '$($source.KeyName)'."
        } else {
            New-ImportResolution -Value $ids[0]
        }
    }
}
