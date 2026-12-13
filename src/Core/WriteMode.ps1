# Write modes and key fields (item-update, change add-upsert).
#
#   insert   creates items only (the default; V1 behavior)
#   update   changes existing items only; a record without a match is invalid
#   upsert   changes a matching item, else creates one
#
# Every write decision is made during validation (design D2-D4), so a dry
# run predicts the real import exactly:
#   Assert-ImportWriteMode    before connecting: key fields given when needed
#   Assert-ImportKeyField     before validating records: key fields mapped
#                             and of a supported type
#   Set-ImportRecordMatch     matches records to items (read-only CAML), sets
#                             Action (Create/Update), ItemId and the item's
#                             current values; adds the key errors
#   Set-ImportRecordChange    for Update records: the changed fields with old
#                             and new values; nothing changed -> Unchanged

$script:WriteModes = @('insert', 'update', 'upsert')
$script:KeyFieldTypes = @('Text', 'Number', 'Integer', 'Choice')

function Get-ImportWriteMode {
    # The effective write mode in lower case ('insert' when not set).
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Options)
    $mode = Get-ObjectPropertyValue $Options.options 'writeMode'
    if (-not $mode) { return 'insert' }
    "$mode".ToLowerInvariant()
}

function Get-ImportKeyFieldName {
    # The configured key field names, without empty entries.
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Options)
    $names = foreach ($name in (Get-ObjectPropertyValue $Options.options 'keyFields')) { if ($name) { [string] $name } }
    , [string[]] @($names)
}

function Assert-ImportWriteMode {
    <#
    .SYNOPSIS
        Before connecting: update and upsert need key fields (item-update
        "Key fields"); key fields in an insert run are ignored with a warning.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Options)
    $mode = Get-ImportWriteMode -Options $Options
    if ($mode -notin $script:WriteModes) {
        throw (New-ImportError -Name 'WriteModeInvalid' -Category InvalidArgument -TargetObject $mode `
                -Message "The write mode '$mode' is not supported. Use one of: $($script:WriteModes -join ', ').")
    }
    $keys = Get-ImportKeyFieldName -Options $Options
    if ($mode -ne 'insert' -and $keys.Count -eq 0) {
        throw (New-ImportError -Name 'KeyFieldsMissing' -Category InvalidArgument -TargetObject $mode `
                -Message ("The write mode '$mode' needs key fields that identify the existing items: set -KeyFields " +
                    'or options.keyFields in the profile.'))
    }
    if ($mode -eq 'insert' -and $keys.Count -gt 0) {
        Write-Warning "keyFields is ignored: the write mode is insert, which only creates items. Use -WriteMode update or upsert to change existing items."
    }
}

function Assert-ImportKeyField {
    <#
    .SYNOPSIS
        Import-level check before validating records (update and upsert):
        every key field is mapped and is Text, Number, Integer or
        single-value Choice. Returns the key fields' descriptors.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets)
    $options = $Context.Options
    if ((Get-ImportWriteMode -Options $options) -eq 'insert') { return , @() }
    $supported = 'Text, Number, Integer or single-value Choice'
    $names = Get-ImportKeyFieldName -Options $options
    $fields = foreach ($name in $names) {
        $target = $Targets | Where-Object { $_.Field -and $_.Field.InternalName -eq $name } | Select-Object -First 1
        if (-not $target) {
            throw (New-ImportError -Name 'KeyFieldInvalid' -Category InvalidArgument -TargetObject $name `
                    -Message ("The key field '$name' is not a target field of the mapping. Key fields must be mapped, " +
                        'by their internal names. Nothing was validated or written.'))
        }
        $field = $target.Field
        if ($field.Type -notin $script:KeyFieldTypes -or (Test-ImportMultiValueField -Field $field)) {
            throw (New-ImportError -Name 'KeyFieldInvalid' -Category InvalidArgument -TargetObject $name `
                    -Message ("The key field '$name' is a $($field.Type) field$(if (Test-ImportMultiValueField -Field $field) { ' with several values' }). " +
                        "Key fields must be $supported fields. Nothing was validated or written."))
        }
        $field
    }
    $fields = @($fields)
    $itemCount = [int] (Get-ObjectPropertyValue $Context.Schema.List 'ItemCount')
    if ($fields.Count -gt 0 -and -not $fields[0].Indexed -and $itemCount -gt $script:ValidationQueryThreshold) {
        throw (New-ImportError -Name 'KeyFieldNotIndexed' -Category InvalidOperation -TargetObject $fields[0].InternalName `
                -Message ("The list has $itemCount items, more than SharePoint lets a query filter on a field that is not indexed, " +
                    "and the first key field '$($fields[0].InternalName)' is not indexed. Index it in the list settings, " +
                    'or list an indexed key field first. Nothing was validated or written.'))
    }
    , $fields
}

function Set-ImportRecordMatch {
    <#
    .SYNOPSIS
        Plans each record's write (item-update, design D2/D3): insert ->
        Create; update/upsert -> looks up the items with the record's key
        (one CAML <In> query per 500 values of the first key field, the
        other key fields compared in memory; text ignores case, as
        SharePoint does) and sets Action, ItemId and Current, or adds the
        key errors. Only reads the list.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes in-memory records only; the list is only read.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $KeyField
    )
    $mode = Get-ImportWriteMode -Options $Context.Options
    if ($mode -eq 'insert' -or $KeyField.Count -eq 0) {
        foreach ($record in $Records) { $record.Action = 'Create' }
        return
    }
    $separator = [string] [char] 0x1E
    $label = ($KeyField.InternalName | ForEach-Object { "'$_'" }) -join ', '

    # Records by key; a key field without a value is an error.
    $groups = [System.Collections.Generic.Dictionary[string, object]]::new()
    foreach ($record in $Records) {
        $values = Get-ObjectPropertyValue $record 'Values'
        $parts = foreach ($field in $KeyField) {
            $name = $field.InternalName
            $value = if ($null -ne $values -and $values.Contains($name)) { $values[$name] } else { $null }
            $part = ConvertTo-ImportComparisonKey $value
            if ($null -eq $part) {
                $hasError = @($record.Issues | Where-Object { $_.Field -eq $name -and $_.Severity -eq 'Error' }).Count -gt 0
                if (-not $hasError) {
                    Add-SourceRecordIssue -Record $record -Severity Error -Code 'key-value-missing' -Field $name `
                        -Message "The key field '$name' has no value, so the record cannot be matched to an item."
                }
            }
            $part
        }
        $parts = @($parts)
        if ($parts.Count -ne $KeyField.Count -or @($parts | Where-Object { $null -eq $_ }).Count -gt 0) { continue }
        $key = $parts -join $separator
        if (-not $groups.ContainsKey($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
        $groups[$key].Add($record)
    }

    foreach ($group in $groups.Values) {
        if ($group.Count -lt 2) { continue }
        foreach ($record in $group) {
            $others = @($group | Where-Object { -not [object]::ReferenceEquals($_, $record) } | ForEach-Object { $_.Locator.Display })
            Add-SourceRecordIssue -Record $record -Severity Error -Code 'key-duplicate-in-source' -Field $KeyField[0].InternalName `
                -Message "The key ($label) is the same as in: $(Format-ImportLocatorList $others). Each key may occur once per import."
        }
    }

    # Existing items with the keys: query the first key field, compare the rest.
    $first = $KeyField[0]
    $queryValues = @(foreach ($group in $groups.Values) { , $group[0].Values[$first.InternalName] })
    $viewFields = @($KeyField.InternalName) + @($Targets | ForEach-Object { $_.Field.InternalName }) | Select-Object -Unique
    $items = [System.Collections.Generic.Dictionary[string, object]]::new()
    foreach ($item in @(Get-ImportListItemMatch -Context $Context -Field $first -Values $queryValues -ViewField $viewFields)) {
        $fieldValues = Get-ImportLoadedValue $item 'FieldValues'
        $key = @(foreach ($field in $KeyField) { "$(ConvertTo-ImportComparisonKey $fieldValues[$field.InternalName])" }) -join $separator
        if (-not $items.ContainsKey($key)) { $items[$key] = [System.Collections.Generic.List[object]]::new() }
        $items[$key].Add($item)
    }

    foreach ($key in $groups.Keys) {
        $group = $groups[$key]
        if ($group.Count -gt 1) { continue }
        $record = $group[0]
        $found = @(if ($items.ContainsKey($key)) { $items[$key] })
        if ($found.Count -gt 1) {
            $ids = ($found | ForEach-Object { Get-ImportLoadedValue $_ 'Id' } | Select-Object -First 5) -join ', '
            Add-SourceRecordIssue -Record $record -Severity Error -Code 'key-ambiguous' -Field $first.InternalName `
                -Message "$($found.Count) list items have this key ($label): item IDs $ids. The record is not written, because it is not clear which item to update."
        } elseif ($found.Count -eq 1) {
            $record.Action = 'Update'
            $record.ItemId = [int] (Get-ImportLoadedValue $found[0] 'Id')
            $record.Current = Get-ImportLoadedValue $found[0] 'FieldValues'
        } elseif ($mode -eq 'update') {
            Add-SourceRecordIssue -Record $record -Severity Error -Code 'key-not-found' -Field $first.InternalName `
                -Message "No list item has this key ($label). The write mode is update, which does not create items."
        } else {
            $record.Action = 'Create'
        }
    }
}

function Get-ImportChangeKey {
    <#
    .SYNOPSIS
        Comparable form of a field value for the Unchanged check (design D4):
        exact text (case and spaces count), invariant numbers, UTC times,
        lookup and user IDs, sorted lists. Returns $null for no value, or
        the undecidable marker for values that cannot be compared reliably
        (URL, managed metadata, pending users, unknown shapes).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Field, [AllowNull()] $Value)
    $undecidable = [pscustomobject]@{ PSTypeName = 'SPListImport.Undecidable' }
    if ($Value -is [System.Management.Automation.PSObject] -and $Value.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        $Value = $Value.PSObject.BaseObject
    }
    if ($null -eq $Value -or ($Value -is [string] -and $Value -eq '')) { return $null }
    $type = "$($Field.Type)"
    if ($type -notmatch '^(Text|Note|Choice|MultiChoice|Number|Integer|Currency|Boolean|DateTime|Lookup|LookupMulti|User|UserMulti)$') { return $undecidable }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        $keys = @(foreach ($item in $Value) { Get-ImportChangeKey -Field ([pscustomobject]@{ Type = $type -replace 'Multi$', '' -replace '^MultiChoice$', 'Choice' }) -Value $item })
        if (@($keys | Where-Object { $_ -is [System.Management.Automation.PSCustomObject] }).Count -gt 0) { return $undecidable }
        $keys = @($keys | Where-Object { $null -ne $_ } | Sort-Object -CaseSensitive)
        if ($keys.Count -eq 0) { return $null }
        return ($keys -join [char] 0x1F)
    }
    if (Test-ImportPendingUser $Value) { return $undecidable }
    switch -Regex ($type) {
        '^(Lookup|User)' {
            $id = Get-ImportLoadedValue $Value 'LookupId'
            if ($null -eq $id) { $id = $Value }
            $number = 0
            if ([int]::TryParse("$id", [ref] $number)) { return "$number" }
            return $undecidable
        }
        '^(Number|Integer|Currency)$' {
            try { return ConvertTo-ImportInvariantText ([decimal] $Value) } catch { return $undecidable }
        }
        '^DateTime$' {
            $key = ConvertTo-ImportComparisonKey $Value
            if ($Value -is [datetime] -or "$key" -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$') { return $key }
            return $undecidable
        }
        '^Boolean$' {
            if ($Value -is [bool]) { return "$Value".ToLowerInvariant() }
            return $undecidable
        }
        default {
            if ($Value -is [string]) { return $Value }
            return $undecidable
        }
    }
}

function Format-ImportChangeValue {
    # Text of an old or new value for the updates file (design D6).
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value)
    if ($Value -is [System.Management.Automation.PSObject] -and $Value.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        $Value = $Value.PSObject.BaseObject
    }
    if ($null -eq $Value) { return '' }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        return (@(foreach ($item in $Value) { Format-ImportChangeValue $item }) -join '; ')
    }
    if ($Value -is [string]) { return $Value }
    if (Test-ImportPendingUser $Value) { return "$($Value.LoginName)" }
    $id = Get-ImportLoadedValue $Value 'LookupId'
    if ($null -ne $id) {
        $text = Get-ImportLoadedValue $Value 'LookupValue'
        return $(if ($text) { "$id ($text)" } else { "$id" })
    }
    $url = Get-ImportLoadedValue $Value 'Url'
    if ($null -ne $url) { return "$url" }
    $label = Get-ImportLoadedValue $Value 'Label'
    if ($null -ne $label) { return "$label|$(Get-ImportLoadedValue $Value 'TermGuid')" }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture) }
    ConvertTo-ImportInvariantText $Value
}

function Set-ImportRecordChange {
    <#
    .SYNOPSIS
        For each Valid Update record (design D4): the mapped fields with a
        value that differs from the item's current value become Changes
        ({ Field; Old; New }). A value that cannot be compared counts as
        changed. A record without changes becomes Unchanged and is not
        written.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes in-memory records only.')]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets
    )
    $fields = @{}
    foreach ($target in $Targets) { if ($target.Field) { $fields[$target.Field.InternalName] = $target.Field } }
    foreach ($record in $Records) {
        if ($record.Status -ne 'Valid' -or $record.Action -ne 'Update') { continue }
        $current = $record.Current
        $changes = [System.Collections.Generic.List[object]]::new()
        foreach ($name in @($record.Values.Keys)) {
            $new = $record.Values[$name]
            if ($null -eq $new -or -not $fields.ContainsKey($name)) { continue }
            $old = if ($current -is [System.Collections.IDictionary] -and $current.Contains($name)) { $current[$name] } else { $null }
            $newKey = Get-ImportChangeKey -Field $fields[$name] -Value $new
            $oldKey = Get-ImportChangeKey -Field $fields[$name] -Value $old
            $decided = $newKey -isnot [System.Management.Automation.PSCustomObject] -and $oldKey -isnot [System.Management.Automation.PSCustomObject]
            if ($decided -and $newKey -ceq $oldKey) { continue }
            $changes.Add([pscustomobject]@{ Field = $name; Old = $old; New = $new })
        }
        $record.Changes = $changes
        if ($changes.Count -eq 0) { $record.Status = 'Unchanged' }
    }
}
