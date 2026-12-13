# Validation stage (record-validation): decides, before anything is written,
# which records can be imported. Used unchanged by the dry run and the real
# import (design D1):
#
#   import-level checks (mapped fields writable, required fields mapped,
#   duplicateCheckFields usable, key fields usable)            -- stop on error
#     -> matching to existing items (update/upsert, WriteMode.ps1): planned
#        action Create/Update per record, key errors
#     -> per record: required values, text length, number range
#     -> cross-record: unique values in the source and in the list,
#        opt-in duplicate detection (duplicateCheckFields)
#     -> status per record: Empty stays Empty; any Error -> Invalid; else Valid
#     -> Update records: changed fields; none -> Unchanged (item-update)
#
# Conversion and resolution issues (and read issues) are already on the
# records; validation adds its own and never stops at the first problem.
# The target list is only read (CAML queries), never changed.

$script:ValidationQueryBatchSize = 500
$script:ValidationQueryThreshold = 5000
$script:ChoiceFillInMaxLength = 255
$script:TextDefaultMaxLength = 255

function Test-ImportFieldDefault {
    # True when SharePoint applies a default value to an omitted field (D6).
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] $Field)
    $null -ne $Field.DefaultValue -and "$($Field.DefaultValue)" -ne ''
}

function ConvertTo-ImportComparisonKey {
    <#
    .SYNOPSIS
        A comparable key of a converted value or of a list item's value
        (design D2): text trimmed and case-insensitive, numbers in invariant
        notation, date-times as UTC, lookups and users by ID, lists of values
        sorted. $null for no value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value)
    if ($Value -is [System.Management.Automation.PSObject] -and $Value.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]) {
        $Value = $Value.PSObject.BaseObject
    }
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IList] -and $Value -isnot [string]) {
        $keys = @(foreach ($item in $Value) { ConvertTo-ImportComparisonKey $item } )
        $keys = @($keys | Where-Object { $null -ne $_ } | Sort-Object)
        if ($keys.Count -eq 0) { return $null }
        return ($keys -join [char] 0x1F)
    }
    $lookupId = Get-ImportLoadedValue $Value 'LookupId'
    if ($null -ne $lookupId) { return "$lookupId" }
    if ($Value -is [System.Management.Automation.PSCustomObject] -and $Value.PSObject.TypeNames -contains 'SPListImport.PendingUser') {
        return "pending:$($Value.LoginName.ToLowerInvariant())"
    }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture) }
    if ($Value -is [string]) {
        $text = $Value.Trim()
        $date = [datetime]::MinValue
        if ($text -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$' -and
            [datetime]::TryParse($text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref] $date)) {
            return $date.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture)
        }
        return $text.ToLowerInvariant()
    }
    (ConvertTo-ImportInvariantText $Value).Trim().ToLowerInvariant()
}

function Get-ImportListItemMatch {
    <#
    .SYNOPSIS
        Items of the target list whose field has one of the given converted
        values: CAML <In> queries in batches of 500, with ViewFields limited
        to ID and the given fields (design D3). Read-only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Values,
        [string[]] $ViewField = @()
    )
    if ($Values.Count -eq 0) { return }
    $connection = if ($Context.Connection) { @{ Connection = $Context.Connection } } else { @{} }
    $name = [System.Security.SecurityElement]::Escape($Field.InternalName)
    $isLookup = $Field.Type -match '^(Lookup|User)'
    $valueType = switch -Regex ($Field.Type) {
        '^(Number|Currency)$' { 'Number' }
        '^(Integer|Counter)$' { 'Integer' }
        '^DateTime$' { 'DateTime' }
        '^(Lookup|User)' { 'Integer' }
        default { 'Text' }
    }
    $valueAttributes = if ($valueType -eq 'DateTime') { " IncludeTimeValue='TRUE' StorageTZ='TRUE'" } else { '' }
    $fieldRefAttributes = if ($isLookup) { " LookupId='TRUE'" } else { '' }
    $viewFields = (@('ID', $Field.InternalName) + $ViewField | Select-Object -Unique |
            ForEach-Object { "<FieldRef Name='$([System.Security.SecurityElement]::Escape($_))'/>" }) -join ''

    for ($start = 0; $start -lt $Values.Count; $start += $script:ValidationQueryBatchSize) {
        $batch = $Values[$start..([Math]::Min($start + $script:ValidationQueryBatchSize, $Values.Count) - 1)]
        $valueXml = ($batch | ForEach-Object {
                $text = if ($isLookup) { "$(Get-ImportComparisonId $_)" } else { ConvertTo-ImportInvariantText $_ }
                "<Value Type='$valueType'$valueAttributes>$([System.Security.SecurityElement]::Escape($text))</Value>"
            }) -join ''
        $query = "<View><ViewFields>$viewFields</ViewFields><Query><Where><In><FieldRef Name='$name'$fieldRefAttributes/>" +
        "<Values>$valueXml</Values></In></Where></Query></View>"
        Get-PnPListItem -List $Context.Schema.List.Id -Query $query -PageSize 2000 @connection
    }
}

function Get-ImportComparisonId {
    param($Value)
    $lookupId = Get-ImportLoadedValue $Value 'LookupId'
    if ($null -ne $lookupId) { $lookupId } else { $Value }
}

function Format-ImportLocatorList {
    # "a, b and 3 more" for messages that name other records.
    param([string[]] $Display)
    $shown = @($Display | Select-Object -First 5)
    $text = $shown -join '; '
    if ($Display.Count -gt $shown.Count) { $text += "; and $($Display.Count - $shown.Count) more" }
    $text
}

function Assert-ImportValidationSetting {
    <#
    .SYNOPSIS
        Import-level checks (stop on error): mapped fields are writable,
        required fields without default are mapped (a real import stops; a
        dry run reports them on every record), and duplicateCheckFields
        names mapped fields. Returns the unmapped required fields.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets)
    $options = $Context.Options
    $listName = $options.listName

    $notWritable = @($Targets | Where-Object { -not $_.Field -or -not $_.Field.Writable })
    if ($notWritable.Count -gt 0) {
        $names = ($notWritable | ForEach-Object { "'$($_.TargetInternalName)'" }) -join ', '
        throw (New-ImportError -Name 'MappedFieldNotWritable' -Category InvalidArgument -TargetObject $listName `
                -Message "Source columns are mapped to fields that cannot be written: $names. Nothing was validated or written.")
    }

    $mapped = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($target in $Targets) { $null = $mapped.Add($target.Field.InternalName) }
    $unmappedRequired = @($Context.Schema.Fields | Where-Object {
            $_.Required -and $_.Writable -and -not $mapped.Contains($_.InternalName) -and -not (Test-ImportFieldDefault -Field $_)
        })
    # Only an insert run must fill every required field; an update keeps the
    # item's values, and in an upsert only the records to create need them.
    if ($unmappedRequired.Count -gt 0 -and $options.run.execute -and (Get-ImportWriteMode -Options $options) -eq 'insert') {
        $names = ($unmappedRequired | ForEach-Object { "'$($_.InternalName)'" }) -join ', '
        throw (New-ImportError -Name 'RequiredFieldUnmapped' -Category InvalidData -TargetObject $listName `
                -Message "Required fields without a default value are not mapped: $names. Nothing was written.")
    }

    foreach ($name in @($options.options.duplicateCheckFields)) {
        if (-not $name) { continue }
        if (-not ($Targets | Where-Object { $_.Field.InternalName -eq $name })) {
            throw (New-ImportError -Name 'DuplicateCheckFieldInvalid' -Category InvalidArgument -TargetObject $name `
                    -Message ("options.duplicateCheckFields names '$name', which is not a target field of the mapping. " +
                    'Use the internal names of mapped fields.'))
        }
    }
    , $unmappedRequired
}

function Test-ImportRecordValue {
    # Per-record checks: required values, text length, number range.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Record,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $UnmappedRequired
    )
    $values = Get-ObjectPropertyValue $Record 'Values'
    if ($null -eq $values) { $values = [ordered]@{} }

    $isUpdate = (Get-ObjectPropertyValue $Record 'Action') -eq 'Update'
    $unmapped = if ($isUpdate) { @() } else { $UnmappedRequired }
    foreach ($field in $unmapped) {
        Add-SourceRecordIssue -Record $Record -Severity Error -Code 'required-value-missing' -Field $field.InternalName `
            -Message "The required field '$($field.InternalName)' has no value: no source column is mapped to it, and it has no default value."
    }

    foreach ($target in $Targets) {
        $field = $target.Field
        $name = $field.InternalName
        $value = if ($values.Contains($name)) { $values[$name] } else { $null }

        if ($null -eq $value) {
            $hasError = @($Record.Issues | Where-Object { $_.Field -eq $name -and $_.Severity -eq 'Error' }).Count -gt 0
            # An empty value in an update keeps the item's value (item-update).
            if ($field.Required -and -not (Test-ImportFieldDefault -Field $field) -and -not $hasError -and -not $isUpdate) {
                Add-SourceRecordIssue -Record $Record -Severity Error -Code 'required-value-missing' -Field $name `
                    -Message "The required field '$name' has no value, and it has no default value."
            }
            continue
        }

        switch -Regex ($field.Type) {
            '^Text$' {
                $max = if ($field.MaxLength) { [int] $field.MaxLength } else { $script:TextDefaultMaxLength }
                if ("$value".Length -gt $max) {
                    Add-SourceRecordIssue -Record $Record -Severity Error -Code 'text-too-long' -Field $name -Value $value `
                        -Message "The value for the field '$name' has $("$value".Length) characters; the maximum is $max."
                }
            }
            '^(Choice|MultiChoice)$' {
                foreach ($item in @($value)) {
                    if ($item -notin @($field.Choices) -and "$item".Length -gt $script:ChoiceFillInMaxLength) {
                        Add-SourceRecordIssue -Record $Record -Severity Error -Code 'text-too-long' -Field $name -Value $item `
                            -Message ("The fill-in value for the field '$name' has $("$item".Length) characters; the maximum is " +
                            "$script:ChoiceFillInMaxLength.")
                    }
                }
            }
            '^(Number|Integer|Currency)$' {
                $number = [decimal] $value
                $min = $field.MinimumValue
                $max = $field.MaximumValue
                if (($null -ne $min -and $number -lt $min) -or ($null -ne $max -and $number -gt $max)) {
                    $range = if ($null -ne $min -and $null -ne $max) { "from $(ConvertTo-ImportInvariantText $min) to $(ConvertTo-ImportInvariantText $max)" }
                    elseif ($null -ne $min) { "at least $(ConvertTo-ImportInvariantText $min)" }
                    else { "at most $(ConvertTo-ImportInvariantText $max)" }
                    Add-SourceRecordIssue -Record $Record -Severity Error -Code 'number-out-of-range' -Field $name -Value $value `
                        -Message "The value for the field '$name' is out of range; allowed is $range."
                }
            }
        }
    }
}

function Test-ImportUniqueValue {
    # Unique fields (design D2-D4): duplicates within the source (all of them
    # invalid) and values that already exist in the list.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets)

    foreach ($target in @($Targets | Where-Object { $_.Field.EnforceUniqueValues })) {
        $field = $target.Field
        $name = $field.InternalName
        $groups = [System.Collections.Generic.Dictionary[string, object]]::new()
        foreach ($record in $Records) {
            $values = Get-ObjectPropertyValue $record 'Values'
            if ($null -eq $values -or -not $values.Contains($name)) { continue }
            $key = ConvertTo-ImportComparisonKey $values[$name]
            if ($null -eq $key) { continue }
            if (-not $groups.ContainsKey($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
            $groups[$key].Add($record)
        }

        foreach ($group in $groups.Values) {
            if ($group.Count -lt 2) { continue }
            foreach ($record in $group) {
                $others = @($group | Where-Object { -not [object]::ReferenceEquals($_, $record) } | ForEach-Object { $_.Locator.Display })
                Add-SourceRecordIssue -Record $record -Severity Error -Code 'unique-duplicate-in-source' -Field $name -Value $record.Values[$name] `
                    -Message "The field '$name' requires unique values, but the same value also occurs in: $(Format-ImportLocatorList $others)."
            }
        }

        $queryValues = @(foreach ($group in $groups.Values) {
                $value = $group[0].Values[$name]
                if (-not (Test-ImportPendingUser $value)) { , $value }
            })
        $existing = @{}
        foreach ($item in @(Get-ImportListItemMatch -Context $Context -Field $field -Values $queryValues)) {
            $key = ConvertTo-ImportComparisonKey ((Get-ImportLoadedValue $item 'FieldValues')[$name])
            if ($null -ne $key -and -not $existing.ContainsKey($key)) { $existing[$key] = Get-ImportLoadedValue $item 'Id' }
        }
        foreach ($key in $groups.Keys) {
            if (-not $existing.ContainsKey($key)) { continue }
            foreach ($record in $groups[$key]) {
                # The item the record updates may keep its own value.
                if ($record.Action -eq 'Update' -and $record.ItemId -eq $existing[$key]) { continue }
                Add-SourceRecordIssue -Record $record -Severity Error -Code 'unique-exists-in-list' -Field $name -Value $record.Values[$name] `
                    -Message "The field '$name' requires unique values, and the list already has an item with this value (item ID $($existing[$key]))."
            }
        }
    }
}

function Test-ImportDuplicateRecord {
    # Opt-in duplicate detection (design D5): warning possible-duplicate when
    # all duplicateCheckFields equal another record or an existing item.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Targets)

    $names = @($Context.Options.options.duplicateCheckFields | Where-Object { $_ })
    if ($names.Count -eq 0) { return }
    $fields = @(foreach ($name in $names) { ($Targets | Where-Object { $_.Field.InternalName -eq $name } | Select-Object -First 1).Field })
    $label = ($fields.InternalName | ForEach-Object { "'$_'" }) -join ', '
    $separator = [string] [char] 0x1E

    $groups = [System.Collections.Generic.Dictionary[string, object]]::new()
    foreach ($record in $Records) {
        $values = Get-ObjectPropertyValue $record 'Values'
        if ($null -eq $values) { continue }
        $keys = @(foreach ($field in $fields) { "$(ConvertTo-ImportComparisonKey $values[$field.InternalName])" })
        if (-not ($keys | Where-Object { $_ })) { continue }
        $key = $keys -join $separator
        if (-not $groups.ContainsKey($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
        $groups[$key].Add($record)
    }

    foreach ($group in $groups.Values) {
        if ($group.Count -lt 2) { continue }
        foreach ($record in $group) {
            $others = @($group | Where-Object { -not [object]::ReferenceEquals($_, $record) } | ForEach-Object { $_.Locator.Display })
            Add-SourceRecordIssue -Record $record -Severity Warning -Code 'possible-duplicate' `
                -Message "Possible duplicate: $label equal those of $(Format-ImportLocatorList $others)."
        }
    }

    $first = $fields[0]
    $itemCount = [int] (Get-ObjectPropertyValue $Context.Schema.List 'ItemCount')
    if (Test-ImportMultiValueField -Field $first) {
        Write-Warning "The duplicate check against the list was skipped: its first field '$($first.InternalName)' holds several values. List a single-value field first in duplicateCheckFields."
        return
    }
    if (-not $first.Indexed -and $itemCount -gt $script:ValidationQueryThreshold) {
        Write-Warning ("The duplicate check against the list was skipped: the list has $itemCount items and the first field " +
            "'$($first.InternalName)' of duplicateCheckFields is not indexed. Index it, or list an indexed field first.")
        return
    }

    $queryValues = @(foreach ($group in $groups.Values) {
            $value = $group[0].Values[$first.InternalName]
            if ($null -ne $value -and -not (Test-ImportPendingUser $value)) { , $value }
        })
    $existing = @{}
    $others = @($fields | Select-Object -Skip 1 | ForEach-Object { $_.InternalName })
    foreach ($item in @(Get-ImportListItemMatch -Context $Context -Field $first -Values $queryValues -ViewField $others)) {
        $fieldValues = Get-ImportLoadedValue $item 'FieldValues'
        $key = @(foreach ($field in $fields) { "$(ConvertTo-ImportComparisonKey $fieldValues[$field.InternalName])" }) -join $separator
        if (-not $existing.ContainsKey($key)) { $existing[$key] = Get-ImportLoadedValue $item 'Id' }
    }
    foreach ($key in $groups.Keys) {
        if (-not $existing.ContainsKey($key)) { continue }
        foreach ($record in $groups[$key]) {
            Add-SourceRecordIssue -Record $record -Severity Warning -Code 'possible-duplicate' `
                -Message "Possible duplicate: $label equal those of the existing list item ID $($existing[$key])."
        }
    }
}

function Test-ImportRecord {
    <#
    .SYNOPSIS
        Stage 5: validates every record and sets its status (Empty, Invalid,
        Valid), before anything is written (record-validation).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    $fieldsByName = @{}
    foreach ($field in @($Context.Schema.Fields)) { $fieldsByName[$field.InternalName] = $field }
    $targets = @(foreach ($row in @(Get-ImportMappedRow -Mapping $Context.Mapping)) {
            [pscustomobject]@{ SourceField = $row.SourceField; TargetInternalName = $row.TargetInternalName; Field = $fieldsByName[$row.TargetInternalName] }
        })

    $unmappedRequired = Assert-ImportValidationSetting -Context $Context -Targets $targets
    $keyFields = Assert-ImportKeyField -Context $Context -Targets $targets

    $records = @($Context.Records | Where-Object { $_.Status -ne 'Empty' })
    Set-ImportRecordMatch -Context $Context -Records $records -Targets $targets -KeyField $keyFields
    foreach ($record in $records) {
        Test-ImportRecordValue -Record $record -Targets $targets -UnmappedRequired $unmappedRequired
    }
    Test-ImportUniqueValue -Context $Context -Records $records -Targets $targets
    Test-ImportDuplicateRecord -Context $Context -Records $records -Targets $targets

    foreach ($record in $records) {
        $record.Status = if (@($record.Issues | Where-Object Severity -EQ 'Error').Count -gt 0) { 'Invalid' } else { 'Valid' }
    }
    Set-ImportRecordChange -Records $records -Targets $targets

    $valid = @($records | Where-Object Status -EQ 'Valid').Count
    $unchanged = @($records | Where-Object Status -EQ 'Unchanged').Count
    $duplicates = @($records | Where-Object { @($_.Issues | Where-Object Code -EQ 'possible-duplicate').Count -gt 0 }).Count
    $message = 'Validated {0} record(s): {1} valid, {2} invalid, {3} empty.' -f
    $records.Count, $valid, ($records.Count - $valid - $unchanged), (@($Context.Records).Count - $records.Count)
    if ((Get-ImportWriteMode -Options $Context.Options) -ne 'insert') {
        $message += ' {0} to create, {1} to update, {2} unchanged.' -f @($records | Where-Object { $_.Status -eq 'Valid' -and $_.Action -eq 'Create' }).Count,
        @($records | Where-Object { $_.Status -eq 'Valid' -and $_.Action -eq 'Update' }).Count, $unchanged
    }
    if (@($Context.Options.options.duplicateCheckFields | Where-Object { $_ }).Count -gt 0) {
        $message += " $duplicates possible duplicate(s)."
    }
    Write-Information -MessageData $message -Tags 'SPListImport', 'Validation'
}
