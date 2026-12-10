# Opt-in integration test of record validation against the real test list.
# Configuration and the required test list: tests/Integration/README.md.
# Validation only reads: the list items' Modified values must be unchanged.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }

    function Get-ItemSnapshot($Context) {
        @(Get-PnPListItem -List $Context.Schema.List.Id -Fields 'ID', 'Modified', 'ItCode' -PageSize 500 -Connection $Context.Connection |
                ForEach-Object { "$($_.Id)|$($_.FieldValues['Modified'].ToUniversalTime().ToString('o'))|$($_.FieldValues['ItCode'])" } | Sort-Object)
    }
}

Describe 'Record validation against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $bound = @{ SiteUrl = $siteUrl; List = $listName; ClientId = $env:SPLISTIMPORT_IT_CLIENTID }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $bound.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $bound.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }
        $script:context = & (Get-Module SPListImport) {
            param($Bound)
            $options = Get-ImportOption -BoundParameters $Bound
            $context = @{ Options = $options; Connection = $null; AuthenticationMethod = $null; Schema = $null; IsDryRun = $true }
            $context.Connection = Connect-ImportTarget -Context $context
            Get-ImportTargetSchema -Context $context 6>$null
            $context
        } $bound

        $script:before = Get-ItemSnapshot $context
        $existing = $before | ForEach-Object { $_.Split('|')[2] } | Where-Object { $_ } | Select-Object -First 1
        $script:existingCode = $existing

        & (Get-Module SPListImport) {
            param($C, $Code)
            $C.Mapping = [pscustomobject]@{ Rows = @(
                    [pscustomobject]@{ SourceField = 'Name'; TargetInternalName = 'ItText'; TargetType = 'Text' }
                    [pscustomobject]@{ SourceField = 'Code'; TargetInternalName = 'ItCode'; TargetType = 'Text' }
                ) }
            $C.Records = [System.Collections.Generic.List[object]]::new()
            foreach ($row in 2, 3) {
                $record = New-SourceRecord -Source 'it.csv' -Display "it.csv, row $row"
                $record.Values = [ordered]@{ ItText = "Integration $row"; ItCode = if ($row -eq 2) { $Code } else { "it-new-$([guid]::NewGuid().ToString('N'))" } }
                $C.Records.Add($record)
            }
            Test-ImportRecord -Context $C 6>$null
        } $context $existingCode
        $script:after = Get-ItemSnapshot $context
    }

    It 'needs an item with a value in the unique field ItCode' {
        $existingCode | Should -Not -BeNullOrEmpty -Because 'the test list needs one item with ItCode set'
    }

    It 'reports unique-exists-in-list for an existing value in the dry run' {
        @($context.Records[0].Issues.Code) | Should -Contain 'unique-exists-in-list'
        $context.Records[0].Status | Should -Be 'Invalid'
        $context.Records[1].Status | Should -Be 'Valid'
    }

    It 'leaves the list items and their Modified values unchanged' {
        $after | Should -Be $before
    }
}
