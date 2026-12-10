# Opt-in integration test of the real import against the test list.
# Configuration and the required test list: tests/Integration/README.md.
# It ADDS items (marked with a per-run ItText prefix) and checks that every
# item present before the run is unchanged afterwards.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }
    $script:snapshotFields = @('ID', 'Modified', 'Title', 'ItText', 'ItNumber', 'ItChoice')

    function Get-ItemSnapshot($Connection, $ListId) {
        @(Get-PnPListItem -List $ListId -Fields $snapshotFields -PageSize 500 -Connection $Connection | ForEach-Object {
                $values = $_.FieldValues
                ($snapshotFields | ForEach-Object {
                    $value = $values[$_]
                    if ($value -is [datetime]) { $value.ToUniversalTime().ToString('o') } else { "$value" }
                }) -join '|'
            } | Sort-Object)
    }
}

Describe 'Import execution against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $script:run = [guid]::NewGuid().ToString('N').Substring(0, 8)
        $source = Join-Path $TestDrive 'execution.csv'
        @(
            'Title,ItText,ItNumber,ItChoice'
            "Execution A,it-exec-$run-a,10,Open"
            "Execution B,it-exec-$run-b,500,Open"
            "Execution C,it-exec-$run-c,20,Closed"
        ) | Set-Content -LiteralPath $source -Encoding utf8

        $script:LastContext = $null
        # Capture the run context instead of writing report files (reports are covered by unit tests).
        Mock -ModuleName SPListImport Write-ImportReport { $script:LastContext = $Context; Join-Path $TestDrive 'report.json' }

        $arguments = @{
            Path = $source; SiteUrl = $siteUrl; List = $listName; ClientId = $env:SPLISTIMPORT_IT_CLIENTID
            Execute = $true; Confirm = $false; BatchSize = 2; ReportDirectory = (Join-Path $TestDrive 'reports')
        }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $arguments.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $arguments.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }

        # The snapshot before the run needs the list; a dry run gives the connection and schema.
        $dry = @{} + $arguments
        $dry.Remove('Execute'); $dry.Remove('Confirm')
        $null = Import-SPListData @dry 6>$null 3>$null
        $script:connection = $LastContext.Connection
        $script:listId = $LastContext.Schema.List.Id
        $script:before = Get-ItemSnapshot $connection $listId

        $script:result = Import-SPListData @arguments 6>$null 3>$null
        $script:context = $LastContext
        $script:after = Get-ItemSnapshot $connection $listId
    }

    It 'creates the valid records and skips the invalid one' {
        $result.IsDryRun | Should -BeFalse
        $result.Created | Should -Be 2
        @($context.Records.Status) | Should -Be @('Created', 'Invalid', 'Created')
        @($context.Records[1].Issues.Code) | Should -Contain 'number-out-of-range'
        $result.FailedRecordsPath | Should -BeNullOrEmpty
    }

    It 'returns item IDs that exist with the expected values' {
        foreach ($index in 0, 2) {
            $record = $context.Records[$index]
            $record.ItemId | Should -BeGreaterThan 0
            $item = Get-PnPListItem -List $listId -Id $record.ItemId -Connection $connection
            $item.FieldValues['ItText'] | Should -Be $record.Values['ItText']
            $item.FieldValues['ItNumber'] | Should -Be $record.Values['ItNumber']
            $item.FieldValues['ItChoice'] | Should -Be $record.Values['ItChoice']
        }
    }

    It 'leaves every item present before the run unchanged' {
        $createdIds = @($context.Records | Where-Object Status -EQ 'Created' | ForEach-Object { "$($_.ItemId)" })
        $unchanged = @($after | Where-Object { $_.Split('|')[0] -notin $createdIds })
        $unchanged | Should -Be $before
        $after.Count | Should -Be ($before.Count + 2)
    }
}
