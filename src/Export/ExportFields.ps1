# List export: the exported fields (design D3) and their column headers (D4).

function Select-ExportField {
    <#
    .SYNOPSIS
        The fields to export. Without -Name: every writable and supported
        field, in the schema's field order (the importer's target fields).
        With -Name: exactly the named fields, in this order, by internal
        name first, then display name (case-insensitive); read-only fields
        included. Stops naming every unknown or ambiguous name.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Schema, [string[]] $Name)

    $fields = @($Schema.Fields)
    if (-not $Name) { return @($fields | Where-Object { $_.Writable -and $_.Supported }) }

    $selected = [System.Collections.Generic.List[object]]::new()
    $unknown = [System.Collections.Generic.List[string]]::new()
    $ambiguous = [System.Collections.Generic.List[string]]::new()
    foreach ($wanted in $Name) {
        $text = "$wanted".Trim()
        $match = @($fields | Where-Object { $_.InternalName -ceq $text })
        if ($match.Count -eq 0) { $match = @($fields | Where-Object { $_.InternalName -eq $text }) }
        if ($match.Count -eq 0) { $match = @($fields | Where-Object { "$($_.DisplayName)".Trim() -eq $text }) }
        if ($match.Count -eq 0) { $unknown.Add($text); continue }
        if ($match.Count -gt 1) {
            $ambiguous.Add("'$text' ($(($match | ForEach-Object { $_.InternalName }) -join ', '))")
            continue
        }
        if (-not ($selected | Where-Object InternalName -CEQ $match[0].InternalName)) { $selected.Add($match[0]) }
    }
    if ($unknown.Count -gt 0) {
        throw (New-ImportError -Name 'ExportFieldNotFound' -Category ObjectNotFound -TargetObject ($unknown -join ', ') `
                -Message ("The list '$($Schema.List.Title)' has no field named $(($unknown | ForEach-Object { "'$_'" }) -join ', '). " +
                'Give internal or display names.'))
    }
    if ($ambiguous.Count -gt 0) {
        throw (New-ImportError -Name 'ExportFieldAmbiguous' -Category InvalidArgument -TargetObject ($ambiguous -join ', ') `
                -Message ("These display names belong to more than one field of the list '$($Schema.List.Title)': " +
                "$($ambiguous -join '; '). Give the internal name instead."))
    }
    $selected.ToArray()
}

function Get-ExportColumn {
    <#
    .SYNOPSIS
        One column per exported field: { Header; Field }. The header is the
        display name, or the internal name when another exported field has
        the same display name, or when the display name equals the internal
        name of another field of the list (the importer matches internal
        names first, so it would map the column to that field).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Schema, [Parameter(Mandatory)] [object[]] $Field)

    $allFields = @($Schema.Fields)
    foreach ($current in $Field) {
        $display = "$($current.DisplayName)".Trim()
        $sameDisplay = @($Field | Where-Object { $_.InternalName -cne $current.InternalName -and "$($_.DisplayName)".Trim() -eq $display })
        $otherInternal = @($allFields | Where-Object { $_.InternalName -cne $current.InternalName -and $_.InternalName -eq $display })
        $header = if (-not $display -or $sameDisplay.Count -gt 0 -or $otherInternal.Count -gt 0) { $current.InternalName } else { $display }
        [pscustomobject]@{ Header = $header; Field = $current }
    }
}
