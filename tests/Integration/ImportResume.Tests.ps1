# Opt-in integration test of resuming an interrupted import against the test
# list (import-resume). Configuration and the required test list:
# tests/Integration/README.md.
#
# The first run stops on a record that SharePoint itself rejects. The test
# creates an item with the same value in the unique field ItCode right before
# the first write, so validation passed but the server refuses the record.
# With continueOnError false and batch size 1, the third record is not
# attempted. The test then removes its conflicting item and resumes from the
# report: the two remaining records are created and the first one is not
# created again. Items present before the test stay unchanged.

BeforeDiscovery {
    $script:configured = [bool] ($env:SPLISTIMPORT_IT_SITEURL -and $env:SPLISTIMPORT_IT_CLIENTID)
}

BeforeAll {
    . (Join-Path $PSScriptRoot '../Unit/TestHelpers/Initialize-TestEnvironment.ps1')

    $script:siteUrl = $env:SPLISTIMPORT_IT_SITEURL
    $script:listName = if ($env:SPLISTIMPORT_IT_LIST) { $env:SPLISTIMPORT_IT_LIST } else { 'SPListImport Schema Test' }
    $script:snapshotFields = @('ID', 'Modified', 'Title', 'ItText', 'ItCode')

    function Get-ItemSnapshot($Connection, $ListId) {
        @(Get-PnPListItem -List $ListId -Fields $snapshotFields -PageSize 500 -Connection $Connection | ForEach-Object {
                $values = $_.FieldValues
                ($snapshotFields | ForEach-Object {
                    $value = $values[$_]
                    if ($value -is [datetime]) { $value.ToUniversalTime().ToString('o') } else { "$value" }
                }) -join '|'
            } | Sort-Object)
    }

    function Get-RunItem($Connection, $ListId, [string] $Prefix) {
        @(Get-PnPListItem -List $ListId -Fields 'ID', 'ItText' -PageSize 500 -Connection $Connection |
                Where-Object { "$($_.FieldValues['ItText'])" -like "$Prefix*" })
    }
}

Describe 'Resuming an interrupted import against a real test list' -Skip:(-not $configured) {
    BeforeAll {
        $script:run = [guid]::NewGuid().ToString('N').Substring(0, 8)
        $script:prefix = "it-resume-$run-"
        $script:code = "it-resume-$run-code"
        $source = Join-Path $TestDrive 'resume.csv'
        @(
            'Title,ItText,ItCode'
            "Resume A,$($prefix)a,"
            "Resume B,$($prefix)b,$code"
            "Resume C,$($prefix)c,"
        ) | Set-Content -LiteralPath $source -Encoding utf8

        $script:auth = @{ ClientId = $env:SPLISTIMPORT_IT_CLIENTID }
        if ($env:SPLISTIMPORT_IT_THUMBPRINT) {
            $auth.Tenant = $env:SPLISTIMPORT_IT_TENANT
            $auth.CertificateThumbprint = $env:SPLISTIMPORT_IT_THUMBPRINT
        }
        $reports = Join-Path $TestDrive 'reports'

        # Runs after the confirmation, right before the first write: take the
        # snapshot of the existing items, then (first run only) create the
        # conflicting item. The list has no person fields in this test, so
        # skipping the real user resolution changes nothing.
        Mock -ModuleName SPListImport Complete-ImportUserResolution {
            if (-not $script:InjectConflict) { return }
            $script:InjectConflict = $false
            $script:connection = $Context.Connection
            $script:listId = $Context.Schema.List.Id
            $script:before = Get-ItemSnapshot $script:connection $script:listId
            $script:conflict = Add-PnPListItem -List $script:listId -Connection $script:connection `
                -Values @{ Title = 'Resume conflict'; ItText = "$($script:prefix)conflict"; ItCode = $script:code }
        }

        # First run: record B is rejected by SharePoint, record C is not attempted.
        $script:InjectConflict = $true
        $script:first = Import-SPListData -Path $source -SiteUrl $siteUrl -List $listName -ReportDirectory $reports @auth `
            -Execute -Confirm:$false -BatchSize 1 -ContinueOnError $false 6>$null 3>$null
        Remove-PnPListItem -List $listId -Identity $conflict.Id -Force -Connection $connection

        # Resume: the failure is gone.
        $script:second = Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports @auth `
            -Execute -Confirm:$false 6>$null 3>$null
        $script:after = Get-ItemSnapshot $connection $listId
        $script:items = Get-RunItem $connection $listId $prefix
    }

    It 'stops the first run after the record SharePoint rejected' {
        $first.Created | Should -Be 1
        $first.Failed | Should -Be 1
        $report = Get-Content -Raw $first.ReportPath | ConvertFrom-Json
        @($report.records.status) | Should -Be @('Created', 'Failed', 'NotProcessed')
    }

    It 'resumes only the failed and the not attempted record' {
        $second.ResumedFrom | Should -Be (Get-Content -Raw $first.ReportPath | ConvertFrom-Json).run.id
        $second.Created | Should -Be 2
        $second.Total | Should -Be 2
        $report = Get-Content -Raw $second.ReportPath | ConvertFrom-Json
        $report.resume.skippedCreated | Should -Be 1
    }

    It 'creates every record exactly once' {
        @($items | ForEach-Object { $_.FieldValues['ItText'] } | Sort-Object) |
            Should -Be @("$($prefix)a", "$($prefix)b", "$($prefix)c")
    }

    It 'leaves every item that existed before unchanged' {
        foreach ($line in $before) { $after | Should -Contain $line }
        ($after.Count - $before.Count) | Should -Be 3
    }

    It 'refuses to resume again from the first report with an edited source' {
        Add-Content -LiteralPath (Join-Path $TestDrive 'resume.csv') -Value 'Resume D,x,'
        { Import-SPListData -ResumeFrom $first.ReportPath @auth -Execute -Confirm:$false } |
            Should -Throw -ErrorId 'SPListImport.ResumeSourceChanged,*'
        @(Get-RunItem $connection $listId $prefix).Count | Should -Be 3
    }
}
