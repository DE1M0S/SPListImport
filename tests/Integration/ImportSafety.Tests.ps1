# Opt-in integration test of import-safety "Integration test proves existing
# items are unchanged": snapshot every existing item of the test list (ID,
# Modified, all field values), import 20 records, compare.
# Configuration and the required test list: tests/Integration/README.md.
# It ADDS 20 items (ItText starts with it-safety-<run>-).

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

    function Get-ListSnapshot($Connection, $ListId) {
        # ID -> "field=value;..." over every field value SharePoint returns.
        $snapshot = [ordered]@{}
        foreach ($item in Get-PnPListItem -List $ListId -PageSize 500 -Connection $Connection) {
            $values = $item.FieldValues
            $text = ($values.Keys | Sort-Object | ForEach-Object { "$_=$(ConvertTo-SnapshotText $values[$_])" }) -join ';'
            $snapshot["$($item.Id)"] = $text
        }
        $snapshot
    }
}

Describe 'Import safety against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $script:run = [guid]::NewGuid().ToString('N').Substring(0, 8)
        $source = Join-Path $TestDrive 'safety.csv'
        @('Title,ItText,ItNumber') + @(1..20 | ForEach-Object { "Safety $_,it-safety-$run-$_,$_" }) | Set-Content -LiteralPath $source -Encoding utf8

        $script:LastContext = $null
        # Capture the run context instead of writing report files.
        Mock -ModuleName SPListImport Write-ImportReport { $script:LastContext = $Context; Join-Path $TestDrive 'report.json' }

        $arguments = @{ Path = $source; SiteUrl = $siteUrl; List = $listName; ClientId = $env:SPLISTIMPORT_IT_CLIENTID }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $arguments.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $arguments.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }
        $null = Import-SPListData @arguments 6>$null 3>$null
        $script:connection = $LastContext.Connection
        $script:listId = $LastContext.Schema.List.Id
        $script:before = Get-ListSnapshot $connection $listId

        $script:result = Import-SPListData @arguments -Execute -Confirm:$false 6>$null 3>$null
        $script:context = $LastContext
        $script:after = Get-ListSnapshot $connection $listId
    }

    It 'has items before the run, so the comparison means something' {
        $before.Count | Should -BeGreaterThan 0 -Because 'the test list needs existing items (see tests/Integration/README.md)'
    }

    It 'creates the 20 records' {
        $result.Created | Should -Be 20
    }

    It 'leaves every existing item identical: ID, Modified and all field values' {
        foreach ($id in $before.Keys) {
            $after.Contains($id) | Should -BeTrue -Because "item $id existed before the run"
            $after[$id] | Should -Be $before[$id] -Because "item $id must be unchanged"
        }
    }

    It 'adds exactly the new item IDs and nothing else' {
        $added = @($after.Keys | Where-Object { -not $before.Contains($_) } | Sort-Object { [int] $_ })
        $created = @($context.Records | Where-Object Status -EQ 'Created' | ForEach-Object { "$($_.ItemId)" } | Sort-Object { [int] $_ })
        $added | Should -Be $created
        $added.Count | Should -Be 20
    }
}
