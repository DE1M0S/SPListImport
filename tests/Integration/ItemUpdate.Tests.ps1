# Opt-in integration test of item-update and import-safety "Snapshot
# comparison for an upsert": create 5 items of this run, snapshot every item
# of the test list, upsert 3 records keyed on ItCode (2 matching, 1 new),
# compare, then upsert again and expect every record Unchanged.
# Configuration and the required test list: tests/Integration/README.md.
# It ADDS 6 items and UPDATES 2 of them (ItCode starts with IT-UPSERT-<run>-).

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }
    # Content fields compared for the matched items; everything else may change with an update.
    $script:contentFields = @('Title', 'ItText', 'ItNumber', 'ItChoice', 'ItCode')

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
        # ID -> { Text = all field values; Content = the content fields }.
        $snapshot = [ordered]@{}
        foreach ($item in Get-PnPListItem -List $ListId -PageSize 500 -Connection $Connection) {
            $values = $item.FieldValues
            $snapshot["$($item.Id)"] = [pscustomobject]@{
                Text    = ($values.Keys | Sort-Object | ForEach-Object { "$_=$(ConvertTo-SnapshotText $values[$_])" }) -join ';'
                Content = [ordered]@{}
                Values  = $values
            }
            foreach ($name in $contentFields) { $snapshot["$($item.Id)"].Content[$name] = ConvertTo-SnapshotText $values[$name] }
        }
        $snapshot
    }

    function Write-Source([string] $Name, [string[]] $Lines) {
        $path = Join-Path $TestDrive $Name
        @('Title,ItText,ItCode,ItNumber') + $Lines | Set-Content -LiteralPath $path -Encoding utf8
        $path
    }
}

Describe 'Upsert against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $script:run = [guid]::NewGuid().ToString('N').Substring(0, 8).ToUpperInvariant()
        $code = { param($n) "IT-UPSERT-$run-$n" }

        $script:LastContext = $null
        Mock -ModuleName SPListImport Write-ImportReport { $script:LastContext = $Context; Join-Path $TestDrive 'report.json' }
        $script:arguments = @{ SiteUrl = $siteUrl; List = $listName; ClientId = $env:SPLISTIMPORT_IT_CLIENTID }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $arguments.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $arguments.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }

        # Five items of this run (an insert run).
        $seed = Write-Source 'seed.csv' @(1..5 | ForEach-Object { "Upsert $_,it-upsert-$($run.ToLowerInvariant())-$_,$(& $code $_),$_" })
        $script:seeded = Import-SPListData @arguments -Path $seed -Execute -Confirm:$false 6>$null 3>$null
        $script:connection = $LastContext.Connection
        $script:listId = $LastContext.Schema.List.Id
        $script:before = Get-ListSnapshot $connection $listId

        # Records 1 and 2 match (new ItNumber), record 6 is new.
        $script:upsertSource = Write-Source 'upsert.csv' @(
            "Upsert 1,it-upsert-$($run.ToLowerInvariant())-1,$(& $code 1),41"
            "Upsert 2,it-upsert-$($run.ToLowerInvariant())-2,$(& $code 2),42"
            "Upsert 6,it-upsert-$($run.ToLowerInvariant())-6,$(& $code 6),6"
        )
        $script:result = Import-SPListData @arguments -Path $upsertSource -WriteMode upsert -KeyFields ItCode -Execute -Confirm:$false 6>$null 3>$null
        $script:context = $LastContext
        $script:after = Get-ListSnapshot $connection $listId
        $script:matchedIds = @($context.Records | Where-Object Status -EQ 'Updated' | ForEach-Object { "$($_.ItemId)" })

        $script:second = Import-SPListData @arguments -Path $upsertSource -WriteMode upsert -KeyFields ItCode -Execute -Confirm:$false 6>$null 3>$null
        $script:afterSecond = Get-ListSnapshot $connection $listId
    }

    It 'created the five items to compare with' {
        $seeded.Created | Should -Be 5
    }

    It 'updates the two matching items and creates one' {
        $result.Updated | Should -Be 2
        $result.Created | Should -Be 1
        $result.Unchanged | Should -Be 0
        $matchedIds.Count | Should -Be 2
    }

    It 'leaves every unmatched item identical' {
        foreach ($id in $before.Keys) {
            if ($id -in $matchedIds) { continue }
            $after.Contains($id) | Should -BeTrue -Because "item $id existed before the run"
            $after[$id].Text | Should -Be $before[$id].Text -Because "item $id was not matched"
        }
    }

    It 'changes the matched items only in the mapped field with a new value' {
        foreach ($id in $matchedIds) {
            foreach ($name in $contentFields) {
                if ($name -eq 'ItNumber') { continue }
                $after[$id].Content[$name] | Should -Be $before[$id].Content[$name] -Because "$name of item $id was not changed"
            }
            [int] $after[$id].Values['ItNumber'] | Should -BeIn @(41, 42)
        }
    }

    It 'adds exactly one new item ID' {
        $added = @($after.Keys | Where-Object { -not $before.Contains($_) })
        $added.Count | Should -Be 1
        $added[0] | Should -Be "$(($context.Records | Where-Object Status -EQ 'Created').ItemId)"
    }

    It 'finds every record unchanged the second time and writes nothing' {
        $second.Unchanged | Should -Be 3
        $second.Updated + $second.Created | Should -Be 0
        foreach ($id in $after.Keys) { $afterSecond[$id].Text | Should -Be $after[$id].Text -Because "item $id must not be written again" }
    }
}
