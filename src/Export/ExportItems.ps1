# List export: reading the items (design D5), all items by ID or the items
# and fields of a list view. Page by page, so lists above the list view
# threshold can be exported. Folder items are skipped.

$script:ExportPageSize = 2000

# View fields that are not list fields but show one (LinkTitle -> Title).
$script:ExportViewFieldBase = @{
    LinkTitle         = 'Title'
    LinkTitleNoMenu   = 'Title'
    LinkTitle2        = 'Title'
    LinkFilename      = 'FileLeafRef'
    LinkFilenameNoMenu = 'FileLeafRef'
}

function Get-ExportView {
    <#
    .SYNOPSIS
        The list view by title or ID: { Title; Query; Fields }. Query is the
        view's CAML query (filter and sort order); Fields are the schema
        descriptors of its columns (LinkTitle and similar map to their base
        field, other columns that are not list fields are skipped). Stops
        naming the view when the list has none with this name.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context, [Parameter(Mandatory)] [string] $View)

    $schema = $Context.Schema
    $connection = if ($Context.Connection) { @{ Connection = $Context.Connection } } else { @{} }
    try {
        $found = Get-PnPView -List $schema.List.Id -Identity $View @connection -ErrorAction Stop
    } catch {
        throw (New-ImportError -Name 'ExportViewNotFound' -Category ObjectNotFound -TargetObject $View -InnerException $_.Exception `
                -Message "The view '$View' of the list '$($schema.List.Title)' could not be read: $($_.Exception.Message)")
    }
    $found = @($found | Where-Object { $null -ne $_ }) | Select-Object -First 1
    if ($null -eq $found) {
        throw (New-ImportError -Name 'ExportViewNotFound' -Category ObjectNotFound -TargetObject $View `
                -Message "The list '$($schema.List.Title)' has no view named '$View'.")
    }

    $fields = [System.Collections.Generic.List[object]]::new()
    foreach ($name in @(Get-ObjectPropertyValue $found 'ViewFields')) {
        $internal = "$name"
        if ($script:ExportViewFieldBase.ContainsKey($internal)) { $internal = $script:ExportViewFieldBase[$internal] }
        $field = @($schema.Fields | Where-Object InternalName -CEQ $internal) | Select-Object -First 1
        if ($null -eq $field) {
            Write-Verbose "The view column '$name' is not a list field; it is not exported."
            continue
        }
        if (-not ($fields | Where-Object InternalName -CEQ $field.InternalName)) { $fields.Add($field) }
    }
    [pscustomobject]@{
        Title  = "$(Get-ObjectPropertyValue $found 'Title')"
        Query  = "$(Get-ObjectPropertyValue $found 'ViewQuery')"
        Fields = $fields.ToArray()
    }
}

function Get-ExportViewQuery {
    # The CAML query for a view's items, its fields plus ID and FSObjType.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Query, [Parameter(Mandatory)] [string[]] $FieldName)
    $refs = ($FieldName | ForEach-Object { "<FieldRef Name='$([System.Security.SecurityElement]::Escape($_))'/>" }) -join ''
    "<View Scope='RecursiveAll'><Query>$Query</Query><ViewFields>$refs</ViewFields>" +
    "<RowLimit Paged='TRUE'>$($script:ExportPageSize)</RowLimit></View>"
}

function Read-ExportItem {
    <#
    .SYNOPSIS
        The list items to export, without folders: all items ordered by ID,
        or the view's items in its sort order. Reads pages of 2000 items.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [object[]] $Field,
        $View
    )

    $schema = $Context.Schema
    $connection = if ($Context.Connection) { @{ Connection = $Context.Connection } } else { @{} }
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($name in @('ID', 'FSObjType') + @($Field | ForEach-Object { $_.InternalName })) {
        if (-not $names.Contains($name)) { $names.Add($name) }
    }

    try {
        $items = if ($View) {
            Get-PnPListItem -List $schema.List.Id -Query (Get-ExportViewQuery -Query $View.Query -FieldName $names.ToArray()) `
                -PageSize $script:ExportPageSize @connection -ErrorAction Stop
        } else {
            Get-PnPListItem -List $schema.List.Id -Fields $names.ToArray() -PageSize $script:ExportPageSize @connection -ErrorAction Stop
        }
    } catch {
        $hint = if ($View) { ' If the view filters on a column that is not indexed, use an indexed column in its filter, or export without -View.' } else { '' }
        throw (New-ImportError -Name 'ExportReadFailed' -Category ReadError -TargetObject $schema.List.Title -InnerException $_.Exception `
                -Message "The items of the list '$($schema.List.Title)' could not be read: $($_.Exception.Message) No file was written.$hint")
    }
    foreach ($item in @($items)) {
        if ($null -eq $item) { continue }
        $values = Get-ObjectPropertyValue $item 'FieldValues'
        if ("$(Get-ObjectPropertyValue $values 'FSObjType')" -eq '1') { continue }
        $item
    }
}
