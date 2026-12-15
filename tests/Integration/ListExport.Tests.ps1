# Opt-in integration test of list-export "Round-trip value forms": export
# the test list to CSV, then import that file into the same list as an
# upsert dry run keyed on ItCode. Every record with an ItCode must be
# Unchanged, and no item of the list may change (snapshot before and after).
# Configuration and the required test list: tests/Integration/README.md.
# Read-only: it writes nothing to SharePoint.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }

    function ConvertTo-SnapshotText($Value) {
        if ($null -eq $Value) { return '' }
        if ($Value -is [datetime]) { return $Value.ToUniversalTime().ToString('o') }
        if ($Value -is [Microsoft.SharePoint.Client.FieldLookupValue]) { return "lookup:$($Value.LookupId)" }
        if ($Value -is [Microsoft.SharePoint.Client.FieldUrlValue]) { return "url:$($Value.Url)|$($Value.Description)" }
        if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
            return '[' + ((@($Value) | ForEach-Object { ConvertTo-SnapshotText $_ }) -join ',') + ']'
        }
        if ($Value.PSObject.Properties['TermGuid']) { return "term:$($Value.TermGuid)" }
        "$Value"
    }

    function Get-ListSnapshot($Connection) {
        # ID -> all field values as one text.
        $snapshot = [ordered]@{}
        foreach ($item in Get-PnPListItem -List $listName -PageSize 500 -Connection $Connection) {
            $values = $item.FieldValues
            $snapshot["$($item.Id)"] = ($values.Keys | Sort-Object | ForEach-Object { "$_=$(ConvertTo-SnapshotText $values[$_])" }) -join ';'
        }
        $snapshot
    }
}

Describe 'Export and re-import against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $connect = @{ Url = $siteUrl; ClientId = $env:SPLISTIMPORT_IT_CLIENTID; ReturnConnection = $true }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $connect.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $connect.Thumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        } else {
            $connect.Interactive = $true
        }
        $script:connection = Connect-PnPOnline @connect
        $script:before = Get-ListSnapshot $connection

        $script:path = Join-Path $TestDrive 'export.csv'
        $script:export = Export-SPListData -Connection $connection -List $listName -Path $path 6>$null 3>$null

        $script:result = @(Import-SPListData -Connection $connection -List $listName -Path $path -WriteMode upsert -KeyFields ItCode `
                -IncludeDetails 6>$null 3>$null) | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' } | Select-Object -First 1
        $script:records = @($result.Records)
        $script:after = Get-ListSnapshot $connection
    }

    It 'exports every item of the list, ItCode included' {
        $export.ItemCount | Should -Be $before.Count
        $export.Columns.InternalName | Should -Contain 'ItCode'
        $export.Columns.InternalName | Should -Not -Contain 'ItCalculated'
    }

    It 'maps every exported column to its own field' {
        foreach ($column in $export.Columns) {
            $mapping = @($result.Mapping | Where-Object SourceField -EQ $column.Header)
            $mapping.Count | Should -Be 1 -Because "the column '$($column.Header)' is in the file"
            $mapping[0].TargetInternalName | Should -BeExactly $column.InternalName
        }
    }

    It 'finds every record with an ItCode unchanged' {
        $withCode = @($records | Where-Object { $null -ne $_.Values -and $_.Values['ItCode'] })
        $withCode.Count | Should -BeGreaterThan 0
        foreach ($record in $withCode) {
            $record.Status | Should -Be 'Unchanged' -Because "$($record.Locator.Display) is the item's own export ($(@($record.Changes) -join ', '))"
        }
    }

    It 'changes no item of the list' {
        $after.Keys | Should -Be $before.Keys
        foreach ($id in $before.Keys) { $after[$id] | Should -Be $before[$id] -Because "item $id must not change" }
    }
}
