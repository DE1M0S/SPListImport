# Column mapping engine (column-mapping). Pure: no I/O, no SharePoint calls.
#
# Decides which source field is written to which target field (design D1):
#   1. manual mappings (parameter over profile), validated against the schema
#   2. automatic matching for the other source fields, in three stages:
#      internal name -> display name -> normalized name; the first stage with
#      a candidate decides; candidates are writable, supported fields only
#   3. targets claimed by several automatic matches are unmapped (conflict)
#   4. a target claimed by a manual mapping and any other mapping: run error
#   5. coverage: unmapped sources, required targets without a mapping
#
# The result is deterministic: the same inputs give the same rows and issues
# in the same order, whatever the order of the field descriptors.

# Issue codes that stop every run before any record is converted.
$script:MappingRunErrorCodes = @(
    'mapping-target-not-found', 'mapping-target-not-writable', 'mapping-target-unsupported',
    'mapping-target-display-name', 'mapping-duplicate-target'
)

# Origin labels of mapping rows, as the dry-run table shows them.
$script:MappingOriginLabel = @{
    InternalName = 'internal name'; DisplayName = 'display name'; Normalized = 'normalized name'
    Profile = 'profile'; Parameter = 'parameter'; Ignored = 'ignored'
    Interactive = 'interactive'; InteractiveIgnored = 'ignored (interactive)'
    Unmapped = 'unmapped'; Ambiguous = 'ambiguous'; Conflict = 'conflict'
}

function ConvertTo-ImportNormalizedName {
    <#
    .SYNOPSIS
        Normalized form of a field name (design D2): _xHHHH_ escapes decoded,
        diacritics removed (u-umlaut -> u), sharp s -> ss, invariant lower
        case, letters and digits only.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $Name)

    if (-not $Name) { return '' }
    $decoded = [System.Xml.XmlConvert]::DecodeName($Name).Normalize([System.Text.NormalizationForm]::FormD)
    $builder = [System.Text.StringBuilder]::new($decoded.Length)
    foreach ($character in $decoded.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($character) -ne
            [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            $null = $builder.Append($character)
        }
    }
    $folded = $builder.ToString().ToLowerInvariant().Replace([string][char]0x00DF, 'ss')
    -join ($folded.ToCharArray() | Where-Object { [char]::IsLetterOrDigit($_) })
}

function New-ImportMappingIssue {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object; changes no state.')]
    [CmdletBinding()]
    param(
        [ValidateSet('Error', 'Warning')] [string] $Severity,
        [string] $Code,
        [string] $Message,
        [AllowNull()] [string] $SourceField,
        [AllowNull()] [string] $TargetField
    )
    [pscustomobject]@{
        Severity    = $Severity
        Code        = $Code
        SourceField = if ($SourceField) { $SourceField } else { $null }
        TargetField = if ($TargetField) { $TargetField } else { $null }
        Message     = $Message
    }
}

function New-ImportMappingRow {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object; changes no state.')]
    [CmdletBinding()]
    param([AllowNull()] [string] $SourceField, [AllowNull()] $Target, [string] $Origin, [AllowNull()] [string] $TargetName)
    [pscustomobject]@{
        PSTypeName         = 'SPListImport.MappingRow'
        SourceField        = if ($SourceField) { $SourceField } else { $null }
        TargetDisplayName  = if ($Target) { $Target.DisplayName } else { $null }
        TargetInternalName = if ($Target) { $Target.InternalName } elseif ($TargetName) { $TargetName } else { $null }
        TargetType         = if ($Target) { $Target.Type } else { $null }
        Origin             = $script:MappingOriginLabel[$Origin]
    }
}

function Format-ImportFieldList {
    param([object[]] $Field)
    ($Field | ForEach-Object { "$($_.InternalName) ('$($_.DisplayName)')" }) -join ', '
}

function Invoke-ImportColumnMapping {
    <#
    .SYNOPSIS
        Maps source fields to target fields. Returns { Rows, Issues,
        HasErrors, HasRunErrors }.
    .PARAMETER SourceField
        Source field names, in source order.
    .PARAMETER Field
        Field descriptors from schema discovery.
    .PARAMETER Manual
        Manual mappings: source field -> target internal name, or $null to ignore.
    .PARAMETER ManualOrigin
        Source field -> 'profile' | 'parameter' | 'interactive'.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()] [string[]] $SourceField = @(),
        [AllowEmptyCollection()] [object[]] $Field = @(),
        [System.Collections.IDictionary] $Manual = @{},
        [System.Collections.IDictionary] $ManualOrigin = @{}
    )

    $ignoreCase = [System.StringComparer]::OrdinalIgnoreCase
    # Descriptors sorted by internal name: candidate lists, unmapped targets
    # and issue order do not depend on the order schema discovery returned.
    $fields = @($Field | Sort-Object -Property InternalName -CaseSensitive)
    $byInternal = [System.Collections.Generic.Dictionary[string, object]]::new($ignoreCase)
    foreach ($descriptor in $fields) { $byInternal[$descriptor.InternalName] = $descriptor }
    $candidates = @($fields | Where-Object { $_.Writable -and $_.Supported })

    $issues = [System.Collections.Generic.List[object]]::new()
    # source field -> @{ Target; Origin; Manual }
    $decision = [System.Collections.Generic.Dictionary[string, hashtable]]::new($ignoreCase)
    $sourceSet = [System.Collections.Generic.HashSet[string]]::new([string[]] $SourceField, $ignoreCase)

    # 1. Manual mappings, in source order; mappings for missing sources after them.
    $manualKeys = @($Manual.Keys | ForEach-Object { [string] $_ })
    $presentKeys = foreach ($name in $SourceField) { $manualKeys | Where-Object { $ignoreCase.Equals($_, $name) } | Select-Object -First 1 }
    $missingKeys = @($manualKeys | Where-Object { -not $sourceSet.Contains($_) } | Sort-Object -CaseSensitive)
    foreach ($key in $missingKeys) {
        $issues.Add((New-ImportMappingIssue -Severity Warning -Code 'mapping-source-missing' -SourceField $key `
                    -Message "The mapped source field '$key' is not in the source; its mapping is skipped."))
    }
    foreach ($key in @($presentKeys)) {
        $source = $SourceField | Where-Object { $ignoreCase.Equals($_, $key) } | Select-Object -First 1
        $originName = switch ($ManualOrigin[$key]) { 'parameter' { 'Parameter' } 'interactive' { 'Interactive' } default { 'Profile' } }
        $targetName = $Manual[$key]
        if ($null -eq $targetName) {
            $ignored = if ($originName -eq 'Interactive') { 'InteractiveIgnored' } else { 'Ignored' }
            $decision[$source] = @{ Target = $null; Origin = $ignored; Manual = $true }
            continue
        }
        $targetName = [string] $targetName
        $target = if ($byInternal.ContainsKey($targetName)) { $byInternal[$targetName] } else { $null }
        $problem = $null
        if (-not $target) {
            $byDisplay = @($fields | Where-Object { $ignoreCase.Equals($_.DisplayName, $targetName) })
            if ($byDisplay.Count -gt 0) {
                $problem = New-ImportMappingIssue -Severity Error -Code 'mapping-target-display-name' -SourceField $source -TargetField $targetName `
                    -Message ("The source field '$source' is mapped to '$targetName', which is a display name. Mappings use internal " +
                    "names; use $(($byDisplay | ForEach-Object { "'$($_.InternalName)'" }) -join ' or ').")
            } else {
                $problem = New-ImportMappingIssue -Severity Error -Code 'mapping-target-not-found' -SourceField $source -TargetField $targetName `
                    -Message "The source field '$source' is mapped to '$targetName', but the list has no field with that internal name."
            }
        } elseif (-not $target.Writable) {
            $problem = New-ImportMappingIssue -Severity Error -Code 'mapping-target-not-writable' -SourceField $source -TargetField $target.InternalName `
                -Message ("The source field '$source' is mapped to '$($target.InternalName)', which is not writable ($($target.ExclusionReason))." +
                    $(if ($target.Type -eq 'Attachments') { ' Attachments are not supported.' } else { '' }))
        } elseif (-not $target.Supported) {
            $problem = New-ImportMappingIssue -Severity Error -Code 'mapping-target-unsupported' -SourceField $source -TargetField $target.InternalName `
                -Message "The source field '$source' is mapped to '$($target.InternalName)', whose type $($target.Type) is not supported."
        }
        if ($problem) {
            $issues.Add($problem)
            $decision[$source] = @{ Target = $null; TargetName = $targetName; Origin = $originName; Manual = $true; Invalid = $true }
        } else {
            $decision[$source] = @{ Target = $target; Origin = $originName; Manual = $true }
        }
    }

    # 2. Automatic matching for the remaining source fields, in source order.
    $normalizedSource = @{}
    foreach ($name in $SourceField) {
        if ($decision.ContainsKey($name)) { continue }
        $normalized = ConvertTo-ImportNormalizedName $name
        $normalizedSource[$name] = $normalized
        $stages = @(
            @{ Origin = 'InternalName'; Match = @($candidates | Where-Object { $ignoreCase.Equals($_.InternalName, $name) }) }
            @{ Origin = 'DisplayName'; Match = @($candidates | Where-Object { $ignoreCase.Equals($_.DisplayName, $name) }) }
            @{ Origin = 'Normalized'; Match = @(if ($normalized) {
                        $candidates | Where-Object {
                            (ConvertTo-ImportNormalizedName $_.InternalName) -eq $normalized -or
                            (ConvertTo-ImportNormalizedName $_.DisplayName) -eq $normalized
                        }
                    }) }
        )
        $stage = $stages | Where-Object { $_.Match.Count -gt 0 } | Select-Object -First 1
        if (-not $stage) { continue }
        if ($stage.Match.Count -gt 1) {
            $decision[$name] = @{ Target = $null; Origin = 'Ambiguous'; Manual = $false }
            $issues.Add((New-ImportMappingIssue -Severity Warning -Code 'mapping-ambiguous' -SourceField $name `
                        -Message ("The source field '$name' matches several fields by $($script:MappingOriginLabel[$stage.Origin]): " +
                        "$(Format-ImportFieldList $stage.Match). It is not mapped; map it manually or to null.")))
            continue
        }
        $decision[$name] = @{ Target = $stage.Match[0]; Origin = $stage.Origin; Manual = $false }
    }

    # 3. Several automatic matches for one target: unmap all of them.
    $automatic = @($SourceField | Where-Object { $decision.ContainsKey($_) -and -not $decision[$_].Manual -and $decision[$_].Target })
    foreach ($group in $automatic | Group-Object { $decision[$_].Target.InternalName } | Sort-Object Name -CaseSensitive) {
        if ($group.Count -lt 2) { continue }
        $target = $decision[$group.Group[0]].Target
        foreach ($name in $group.Group) { $decision[$name] = @{ Target = $null; Origin = 'Conflict'; Manual = $false } }
        $issues.Add((New-ImportMappingIssue -Severity Warning -Code 'mapping-conflict' -TargetField $target.InternalName `
                    -SourceField ($group.Group -join ', ') `
                    -Message ("The source fields $(($group.Group | ForEach-Object { "'$_'" }) -join ' and ') all match the field " +
                    "$(Format-ImportFieldList $target). None of them is mapped; map one manually.")))
    }

    # 4. A target used by a manual mapping and any other mapping: run error.
    $mapped = @($SourceField | Where-Object { $decision.ContainsKey($_) -and $decision[$_].Target })
    foreach ($group in $mapped | Group-Object { $decision[$_].Target.InternalName } | Sort-Object Name -CaseSensitive) {
        if ($group.Count -lt 2) { continue }
        $target = $decision[$group.Group[0]].Target
        $issues.Add((New-ImportMappingIssue -Severity Error -Code 'mapping-duplicate-target' -TargetField $target.InternalName `
                    -SourceField ($group.Group -join ', ') `
                    -Message ("The source fields $(($group.Group | ForEach-Object { "'$_'" }) -join ' and ') are all mapped to " +
                    "'$($target.InternalName)'. A field can receive values from one source field only.")))
    }

    # 5. Coverage: unmapped sources, required targets without a mapping.
    foreach ($name in $SourceField) {
        if ($decision.ContainsKey($name)) { continue }
        $message = "The source field '$name' matches no writable field and is not imported."
        $normalized = $normalizedSource[$name]
        $blocked = @($fields | Where-Object {
                -not ($_.Writable -and $_.Supported) -and (
                    $ignoreCase.Equals($_.InternalName, $name) -or $ignoreCase.Equals($_.DisplayName, $name) -or
                    ($normalized -and ((ConvertTo-ImportNormalizedName $_.InternalName) -eq $normalized -or
                        (ConvertTo-ImportNormalizedName $_.DisplayName) -eq $normalized)))
            })
        if ($blocked.Count -gt 0) {
            $reasons = ($blocked | ForEach-Object {
                    $why = if (-not $_.Writable) { "not writable: $($_.ExclusionReason)" } else { "unsupported type $($_.Type)" }
                    "'$($_.InternalName)' ($why)"
                }) -join ', '
            $message += " A non-writable target with this name exists: $reasons."
            if (@($blocked | Where-Object Type -EQ 'Attachments').Count -gt 0) { $message += ' Attachments are not supported.' }
        }
        $issues.Add((New-ImportMappingIssue -Severity Warning -Code 'unmapped-source-field' -SourceField $name -Message $message))
    }

    $mappedTargets = [System.Collections.Generic.HashSet[string]]::new($ignoreCase)
    foreach ($name in $SourceField) {
        if ($decision.ContainsKey($name) -and $decision[$name].Target) { $null = $mappedTargets.Add($decision[$name].Target.InternalName) }
    }
    foreach ($descriptor in $fields | Where-Object { $_.Required -and $_.Writable }) {
        if ($mappedTargets.Contains($descriptor.InternalName)) { continue }
        $hasDefault = $null -ne $descriptor.DefaultValue -and "$($descriptor.DefaultValue)" -ne ''
        if ($hasDefault) {
            $issues.Add((New-ImportMappingIssue -Severity Warning -Code 'required-field-unmapped' -TargetField $descriptor.InternalName `
                        -Message "The required field $(Format-ImportFieldList $descriptor) has no source field; SharePoint will use its default value."))
        } else {
            $issues.Add((New-ImportMappingIssue -Severity Error -Code 'required-field-unmapped' -TargetField $descriptor.InternalName `
                        -Message "The required field $(Format-ImportFieldList $descriptor) has no source field and no default value; every item would be rejected."))
        }
    }

    # Rows: every source field in source order, then writable targets without a source.
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $SourceField) {
        if ($decision.ContainsKey($name)) {
            $entry = $decision[$name]
            $rows.Add((New-ImportMappingRow -SourceField $name -Target $entry.Target -Origin $entry.Origin -TargetName $entry['TargetName']))
        } else {
            $rows.Add((New-ImportMappingRow -SourceField $name -Target $null -Origin 'Unmapped'))
        }
    }
    foreach ($descriptor in $fields | Where-Object { $_.Writable -and -not $mappedTargets.Contains($_.InternalName) }) {
        $rows.Add((New-ImportMappingRow -SourceField $null -Target $descriptor -Origin 'Unmapped'))
    }

    $errors = @($issues | Where-Object Severity -EQ 'Error')
    [pscustomobject]@{
        PSTypeName   = 'SPListImport.MappingResult'
        Rows         = $rows.ToArray()
        Issues       = $issues.ToArray()
        HasErrors    = $errors.Count -gt 0
        HasRunErrors = @($errors | Where-Object { $_.Code -in $script:MappingRunErrorCodes }).Count -gt 0
    }
}

function Get-ImportMappedRow {
    # Rows that write a source field into a target field.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Mapping)
    $Mapping.Rows | Where-Object { $_.SourceField -and $_.TargetInternalName -and $_.TargetType }
}
