# Unit tests for the write stage (import-execution) and the failed-records
# file, with New-PnPBatch, Add-PnPListItem and Invoke-PnPBatch mocked.
# Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    function New-Record {
        param([int] $Row, [string] $Status = 'Valid', [System.Collections.Specialized.OrderedDictionary] $Fields)
        if (-not $Fields) { $Fields = [ordered]@{ Name = "Task $Row" } }
        $record = & (Get-Module SPListImport) { param($R, $F) New-SourceRecord -Source 'tasks.csv' -Display "tasks.csv, row $R" -Fields $F } $Row $Fields
        $record.Values = [ordered]@{ Title = "Task $Row" }
        $record.Status = $Status
        $record
    }

    function New-WriteContext {
        param([object[]] $Records, [hashtable] $Bound = @{}, [switch] $DryRun, [string[]] $SourceFields = @('Name'))
        $options = & (Get-Module SPListImport) {
            param($O) Get-ImportOption -BoundParameters (@{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Tasks'; Execute = $true } + $O)
        } $Bound
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($record in $Records) { $list.Add($record) }
        @{
            Options = $options; Records = $list; Connection = $null; IsDryRun = [bool] $DryRun; SourceFields = $SourceFields
            Schema = [pscustomobject]@{ List = [pscustomobject]@{ Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; Title = 'Tasks'; ItemCount = 0 } }
        }
    }

    function Invoke-Write($Context) {
        & (Get-Module SPListImport) { param($C) Write-ImportRecord -Context $C } $Context 6>$null 3>$null
    }

    function New-Detail([int] $Status, [string] $Json) { [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode] $Status; ResponseJson = $Json } }
    function New-Created([int] $Id) { New-Detail 201 ('{{"Id":{0},"ID":{0},"Title":"Item {0}"}}' -f $Id) }
}

Describe 'Write stage' {
    BeforeEach {
        $script:Batches = [System.Collections.Generic.List[object]]::new()   # queued titles per batch
        $script:Queue = $null
        $script:NextId = 300
        # Answer of Invoke-PnPBatch for a queue of titles; default: all created.
        $script:BatchAnswer = { param($Titles) foreach ($title in $Titles) { $script:NextId++; New-Created $script:NextId } }

        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = [System.Collections.Generic.List[string]]::new()
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem {
            if ($Batch) { $script:Queue.Add($Values['Title']); return }
            if ($script:SingleAnswer) { return (& $script:SingleAnswer $Values['Title']) }
            $script:NextId++
            [pscustomobject]@{ Id = $script:NextId }
        }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            $script:Batches.Add(@($script:Queue))
            & $script:BatchAnswer @($script:Queue)
        }
        foreach ($command in 'Set-PnPListItem', 'Remove-PnPListItem', 'Set-PnPField', 'Remove-PnPList') {
            Mock -ModuleName SPListImport $command { throw 'write cmdlet must not be called' }
        }
        $script:SingleAnswer = $null
    }

    AfterEach {
        Should -Invoke -ModuleName SPListImport Set-PnPListItem -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Remove-PnPListItem -Times 0 -Exactly
    }

    Context 'batching' {
        It 'sends 250 valid records in batches of 100, 100 and 50, in source order' {
            $records = @(foreach ($row in 1..250) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records)

            @($script:Batches | ForEach-Object { $_.Count }) | Should -Be @(100, 100, 50)
            $script:Batches[0][0] | Should -Be 'Task 1'
            $script:Batches[2][49] | Should -Be 'Task 250'
            @($records | Where-Object Status -EQ 'Created').Count | Should -Be 250
            $records[0].ItemId | Should -Be 301
            $records[249].ItemId | Should -Be 550
        }

        It 'never passes Invalid or Empty records to SharePoint' {
            $records = @(foreach ($row in 1..10) { New-Record $row })
            $records[2].Status = 'Invalid'
            $records[6].Status = 'Invalid'
            $records[8].Status = 'Empty'
            Invoke-Write (New-WriteContext -Records $records)

            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 7 -Exactly
            $script:Batches[0] | Should -Not -Contain 'Task 3'
            $script:Batches[0] | Should -Not -Contain 'Task 7'
            @($records.Status) | Should -Be @('Created', 'Created', 'Invalid', 'Created', 'Created', 'Created', 'Invalid', 'Created', 'Empty', 'Created')
        }

        It 'writes item by item without a batch when batchSize is 1' {
            $records = @(foreach ($row in 1..3) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -Bound @{ BatchSize = 1 })

            Should -Invoke -ModuleName SPListImport New-PnPBatch -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Invoke-PnPBatch -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 3 -Exactly -ParameterFilter { -not $Batch }
            @($records.ItemId) | Should -Be @(301, 302, 303)
        }

        It 'passes the converted values as a hashtable to the list by ID' {
            $record = New-Record 1
            $record.Values = [ordered]@{ Title = 'Kickoff'; Amount = 1234.5; Tags = @('Red', 'Blue') }
            Invoke-Write (New-WriteContext -Records @($record) -Bound @{ BatchSize = 1 })
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 1 -Exactly -ParameterFilter {
                $null -ne $List -and $Values -is [hashtable] -and
                $Values['Amount'] -eq 1234.5 -and ($Values['Tags'] -join ',') -eq 'Red,Blue'
            }
        }

        It 'writes nothing in a dry run' {
            $records = @(foreach ($row in 1..3) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -DryRun)
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
            @($records.Status) | Should -Be @('Valid', 'Valid', 'Valid')
        }
    }

    Context 'batch size' {
        It 'rejects -BatchSize <_> before connecting' -ForEach 0, 1001 {
            Register-PnPMock
            { Import-SPListData -Path (Join-Path $FixtureRoot 'tabular/comma.csv') -SiteUrl 'https://contoso.sharepoint.com/sites/pmo' -List 'Tasks' -BatchSize $_ } |
                Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException]) -ExpectedMessage '*range*'
            Should -Invoke -ModuleName SPListImport Get-PnPConnection -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'accepts -BatchSize <_>' -ForEach 1, 1000 {
            $options = & (Get-Module SPListImport) { param($B) Get-ImportOption -BoundParameters @{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Tasks'; BatchSize = $B } } $_
            $options.options.batchSize | Should -Be $_
        }

        It 'refuses a batch size outside 1-1000 in the write stage as well' {
            $context = New-WriteContext -Records @(New-Record 1)
            $context.Options = @{ listName = 'Tasks'; options = @{ batchSize = 0; continueOnError = $true } }
            { Invoke-Write $context } | Should -Throw -ErrorId 'SPListImport.BatchSizeInvalid' -ExpectedMessage '*from 1 to 1000*'
        }
    }

    Context 'per-record outcomes' {
        It 'keeps the created items of a batch with one failed request, and fails that one with the server error' {
            $script:BatchAnswer = {
                param($Titles)
                [pscustomobject]@{ ErrorMessage = 'The value of the field Title is too long.'; ResponseCode = 400; Request = 'POST items' }
                New-Created 11
                New-Detail 400 '{"odata.error":{"code":"-2130575162","message":{"lang":"en-US","value":"The field Title exceeds its maximum length."}}}'
                New-Created 13
            }
            $records = @(foreach ($row in 1..3) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records)

            @($records.Status) | Should -Be @('Created', 'Failed', 'Created')
            @($records.ItemId) | Should -Be @(11, $null, 13)
            $records[1].Issues[0].Code | Should -Be 'write-failed'
            $records[1].Issues[0].Message | Should -BeLike '*exceeds its maximum length*'
        }

        It 'uses the BatchResult message when the failed response has no readable error' {
            $script:BatchAnswer = {
                param($Titles)
                [pscustomobject]@{ ErrorMessage = 'List data validation failed.'; ResponseCode = 400; Request = 'POST items' }
                New-Detail 400 ''
            }
            $record = New-Record 1
            Invoke-Write (New-WriteContext -Records @($record))
            $record.Status | Should -Be 'Failed'
            $record.Issues[0].Message | Should -BeLike '*List data validation failed.*'
        }

        It 'makes every record of an interrupted batch Unknown, counted neither as created nor failed' {
            $script:BatchAnswer = { param($Titles) throw [System.IO.IOException]::new('The connection was closed.') }
            $records = @(foreach ($row in 1..4) { New-Record $row })
            $context = New-WriteContext -Records $records
            $output = & (Get-Module SPListImport) { param($C) Write-ImportRecord -Context $C } $context 6>&1 3>&1

            @($records.Status | Select-Object -Unique) | Should -Be 'Unknown'
            $records[0].Issues[0].Code | Should -Be 'write-outcome-unknown'
            $records[0].Issues[0].Severity | Should -Be 'Warning'
            "$(@($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })[-1].MessageData)" |
                Should -Be 'Created 0 item(s); 0 failed; 4 unknown.'
            "$(@($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })[-1])" |
                Should -BeLike '4 record(s) have an unknown outcome*Check the list*before re-importing*not retried.'
        }

        It 'makes a record Unknown when SharePoint reports success without an item ID' {
            $script:BatchAnswer = { param($Titles) New-Detail 201 '{}' }
            $record = New-Record 1
            Invoke-Write (New-WriteContext -Records @($record))
            $record.Status | Should -Be 'Unknown'
            $record.ItemId | Should -BeNullOrEmpty
        }

        It 'makes the whole batch Unknown when the details do not line up with the requests' {
            $script:BatchAnswer = { param($Titles) New-Created 1 }
            $records = @(New-Record 1; New-Record 2)
            Invoke-Write (New-WriteContext -Records $records)
            @($records.Status) | Should -Be @('Unknown', 'Unknown')
        }

        It 'reads the item ID from a verbose (d) response' {
            $script:BatchAnswer = { param($Titles) New-Detail 201 '{"d":{"Id":312,"Title":"x"}}' }
            $record = New-Record 5
            Invoke-Write (New-WriteContext -Records @($record))
            $record.Status | Should -Be 'Created'
            $record.ItemId | Should -Be 312
        }

        It 'with batchSize 1, fails a record on a server error and makes it Unknown on a connection error' {
            $script:SingleAnswer = {
                param($Title)
                if ($Title -eq 'Task 1') { throw [System.InvalidOperationException]::new('The field Title exceeds its maximum length.') }
                if ($Title -eq 'Task 2') { throw [System.Net.Http.HttpRequestException]::new('No such host is known.') }
                [pscustomobject]@{ Id = 40 }
            }
            $records = @(foreach ($row in 1..3) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -Bound @{ BatchSize = 1 })
            @($records.Status) | Should -Be @('Failed', 'Unknown', 'Created')
            $records[2].ItemId | Should -Be 40
        }

        It 'never retries Unknown records' {
            $script:BatchAnswer = { param($Titles) throw [System.TimeoutException]::new('timeout') }
            $records = @(foreach ($row in 1..5) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -Bound @{ BatchSize = 2 })
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 5 -Exactly
            Should -Invoke -ModuleName SPListImport Invoke-PnPBatch -Times 3 -Exactly
        }
    }

    Context 'continueOnError' {
        BeforeEach {
            $script:BatchAnswer = {
                param($Titles)
                foreach ($title in $Titles) {
                    if ($title -eq 'Task 15') { New-Detail 400 '{"error":{"message":"Invalid value."}}' }
                    else { $script:NextId++; New-Created $script:NextId }
                }
            }
        }

        It 'stops after the batch with a failure when continueOnError is false; the 30 later records stay Valid' {
            $records = @(foreach ($row in 1..50) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -Bound @{ BatchSize = 10; ContinueOnError = $false })

            Should -Invoke -ModuleName SPListImport Invoke-PnPBatch -Times 2 -Exactly
            @($records | Where-Object Status -EQ 'Created').Count | Should -Be 19
            $records[14].Status | Should -Be 'Failed'
            $records[14].Issues[0].Message | Should -BeLike '*Invalid value.*'
            @($records | Where-Object Status -EQ 'Valid').Count | Should -Be 30
        }

        It 'continues after a failure by default' {
            $records = @(foreach ($row in 1..50) { New-Record $row })
            Invoke-Write (New-WriteContext -Records $records -Bound @{ BatchSize = 10 })
            Should -Invoke -ModuleName SPListImport Invoke-PnPBatch -Times 5 -Exactly
            @($records | Where-Object Status -EQ 'Created').Count | Should -Be 49
        }
    }
}

Describe 'Write stage with updates (item-update)' {
    BeforeAll {
        function New-UpdateRecord {
            param([int] $Row, [int] $ItemId, [System.Collections.IDictionary] $Changed)
            $record = New-Record $Row
            $record.Values = [ordered]@{ Title = "Task $Row"; Code = "P-$Row" }
            foreach ($key in $Changed.Keys) { $record.Values[$key] = $Changed[$key] }
            $record.Action = 'Update'
            $record.ItemId = $ItemId
            $changes = [System.Collections.Generic.List[object]]::new()
            foreach ($key in $Changed.Keys) { $changes.Add([pscustomobject]@{ Field = $key; Old = 'Open'; New = $Changed[$key] }) }
            $record.Changes = $changes
            $record
        }
        function New-CreateRecord([int] $Row) { $record = New-Record $Row; $record.Action = 'Create'; $record }
    }

    BeforeEach {
        $script:Queue = $null
        $script:Batches = [System.Collections.Generic.List[object]]::new()
        $script:NextId = 300
        $script:BatchAnswer = {
            param($Requests)
            foreach ($request in $Requests) {
                if ($request.Kind -eq 'Set') { New-Detail 204 '' } else { $script:NextId++; New-Created $script:NextId }
            }
        }
        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = [System.Collections.Generic.List[object]]::new()
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem {
            if ($Batch) { $script:Queue.Add([pscustomobject]@{ Kind = 'Add'; Title = $Values['Title'] }); return }
            $script:NextId++
            [pscustomobject]@{ Id = $script:NextId }
        }
        Mock -ModuleName SPListImport Set-PnPListItem {
            if ($Batch) { $script:Queue.Add([pscustomobject]@{ Kind = 'Set'; Identity = "$($Identity.Id)"; Values = $Values; UpdateType = "$UpdateType" }); return }
            [pscustomobject]@{ Id = $Identity.Id }
        }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            $script:Batches.Add(@($script:Queue))
            & $script:BatchAnswer @($script:Queue)
        }
        Mock -ModuleName SPListImport Remove-PnPListItem { throw 'must not be called' }
    }

    AfterEach {
        Should -Invoke -ModuleName SPListImport Remove-PnPListItem -Times 0 -Exactly
    }

    It 'queues creates and updates in one batch, in source order' {
        $records = @(
            New-CreateRecord 1
            New-UpdateRecord 2 17 ([ordered]@{ Status = 'Done' })
            New-CreateRecord 3
        )
        Invoke-Write (New-WriteContext -Records $records -Bound @{ WriteMode = 'upsert'; KeyFields = @('Code') })
        $script:Batches.Count | Should -Be 1
        @($script:Batches[0].Kind) | Should -Be @('Add', 'Set', 'Add')
        @($records.Status) | Should -Be @('Created', 'Updated', 'Created')
        $records[1].ItemId | Should -Be 17
        $records[2].ItemId | Should -Be 302
    }

    It 'sends only the changed fields, as a regular update of the matched item' {
        $record = New-UpdateRecord 2 17 ([ordered]@{ Status = 'Done'; Due = '2026-03-01T00:00:00Z' })
        Invoke-Write (New-WriteContext -Records @($record) -Bound @{ WriteMode = 'update'; KeyFields = @('Code') })
        $request = $script:Batches[0][0]
        $request.Identity | Should -Be '17'
        $request.UpdateType | Should -Be 'Update'
        @($request.Values.Keys | Sort-Object) | Should -Be @('Due', 'Status')
        $request.Values['Status'] | Should -Be 'Done'
    }

    It 'updates item by item without a batch when batchSize is 1' {
        $records = @(New-UpdateRecord 2 17 ([ordered]@{ Status = 'Done' }); New-CreateRecord 3)
        Invoke-Write (New-WriteContext -Records $records -Bound @{ WriteMode = 'upsert'; KeyFields = @('Code'); BatchSize = 1 })
        Should -Invoke -ModuleName SPListImport Set-PnPListItem -Times 1 -Exactly -ParameterFilter { -not $Batch -and $Identity.Id -eq 17 -and "$UpdateType" -eq 'Update' }
        Should -Invoke -ModuleName SPListImport New-PnPBatch -Times 0 -Exactly
        @($records.Status) | Should -Be @('Updated', 'Created')
    }

    It 'never writes an Unchanged record' {
        $unchanged = New-UpdateRecord 2 17 ([ordered]@{})
        $unchanged.Status = 'Unchanged'
        Invoke-Write (New-WriteContext -Records @($unchanged, (New-CreateRecord 3)) -Bound @{ WriteMode = 'upsert'; KeyFields = @('Code') })
        @($script:Batches[0].Kind) | Should -Be @('Add')
        $unchanged.Status | Should -Be 'Unchanged'
    }

    It 'resolves a mixed upsert batch: 40 created, 59 updated, 1 failed' {
        $records = @(1..100 | ForEach-Object { if ($_ % 5 -lt 2) { New-CreateRecord $_ } else { New-UpdateRecord $_ (1000 + $_) ([ordered]@{ Status = 'Done' }) } })
        $failing = $records | Where-Object Action -EQ 'Update' | Select-Object -Last 1
        $script:BatchAnswer = {
            param($Requests)
            foreach ($request in $Requests) {
                if ($request.Kind -eq 'Set' -and $request.Identity -eq "$($failing.ItemId)") {
                    New-Detail 400 '{"odata.error":{"message":{"value":"The item was changed by another user."}}}'
                    [pscustomobject]@{ ErrorMessage = 'The item was changed by another user.' }
                } elseif ($request.Kind -eq 'Set') { New-Detail 204 '' } else { $script:NextId++; New-Created $script:NextId }
            }
        }
        $context = New-WriteContext -Records $records -Bound @{ WriteMode = 'upsert'; KeyFields = @('Code') }
        $output = & (Get-Module SPListImport) { param($C) Write-ImportRecord -Context $C } $context 6>&1 3>$null
        @($records | Where-Object Status -EQ 'Created').Count | Should -Be 40
        @($records | Where-Object Status -EQ 'Updated').Count | Should -Be 59
        $failing.Status | Should -Be 'Failed'
        $failing.Issues[0].Message | Should -BeLike "SharePoint did not update item $($failing.ItemId): The item was changed by another user.*"
        "$(@($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })[-1].MessageData)" |
            Should -Be 'Created 40 item(s); updated 59; 1 failed; 0 unknown.'
    }

    It 'makes updates of an interrupted batch Unknown' {
        $script:BatchAnswer = { param($Requests) throw [System.IO.IOException]::new('The connection was closed.') }
        $record = New-UpdateRecord 2 17 ([ordered]@{ Status = 'Done' })
        Invoke-Write (New-WriteContext -Records @($record) -Bound @{ WriteMode = 'update'; KeyFields = @('Code') })
        $record.Status | Should -Be 'Unknown'
        $record.Issues[0].Message | Should -BeLike '*whether item 17 was updated*'
    }

    It 'marks a single update that fails on the server as Failed' {
        Mock -ModuleName SPListImport Set-PnPListItem { throw 'Access denied.' }
        $record = New-UpdateRecord 2 17 ([ordered]@{ Status = 'Done' })
        Invoke-Write (New-WriteContext -Records @($record) -Bound @{ WriteMode = 'update'; KeyFields = @('Code'); BatchSize = 1 })
        $record.Status | Should -Be 'Failed'
        $record.Issues[0].Message | Should -BeLike '*did not update item 17: Access denied.*'
    }
}

Describe 'Failed-records file' {
    BeforeAll {
        function Write-FailedFile($Context) {
            & (Get-Module SPListImport) { param($C) Write-ImportFailedRecord -Context $C } $Context 6>$null
        }
    }

    It 'writes exactly the Failed and Unknown records with their original values' {
        $reports = Join-Path $TestDrive 'reports-a'
        $records = @(
            New-Record 2 'Created' ([ordered]@{ Name = 'Kickoff'; Amount = '1.234,50'; Tags = 'Red' })
            New-Record 3 'Failed' ([ordered]@{ Name = 'Review, final'; Amount = '12'; Tags = [object[]] @('Red', 'Blue') })
            New-Record 4 'Unknown' ([ordered]@{ Name = 'Say "hi"'; Amount = [decimal] 1.5; Tags = $null })
            New-Record 5 'Invalid' ([ordered]@{ Name = 'Broken'; Amount = 'x'; Tags = $null })
        )
        & (Get-Module SPListImport) { param($R) Add-SourceRecordIssue -Record $R -Code 'write-failed' -Message 'SharePoint did not create the item: too long' } $records[1]
        $context = New-WriteContext -Records $records -Bound @{ ReportDirectory = $reports } -SourceFields @('Name', 'Amount', 'Tags')

        $path = Write-FailedFile $context
        $path | Should -Exist
        (Split-Path $path -Leaf) | Should -Be "$($context.RunId).failed.csv"
        $context.RunId | Should -Match '^\d{8}T\d{6}Z-[0-9a-f]{4}$'

        $bytes = [System.IO.File]::ReadAllBytes($path)
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        $rows = @(Import-Csv -LiteralPath $path)
        $rows.Count | Should -Be 2
        @($rows[0].PSObject.Properties.Name) | Should -Be @('Locator', 'Status', 'IssueCodes', 'IssueMessages', 'Name', 'Amount', 'Tags')
        $rows[0].Locator | Should -Be 'tasks.csv, row 3'
        $rows[0].Status | Should -Be 'Failed'
        $rows[0].IssueCodes | Should -Be 'write-failed'
        $rows[0].Name | Should -Be 'Review, final'
        $rows[0].Tags | Should -Be 'Red;Blue'
        $rows[1].Name | Should -Be 'Say "hi"'
        $rows[1].Amount | Should -Be '1.5'
    }

    It 're-reads through the CSV source adapter with the same values' {
        $reports = Join-Path $TestDrive 'reports-b'
        $record = New-Record 7 'Failed' ([ordered]@{ Title = 'Kickoff; phase 1'; Due = '01.03.2024'; Amount = '1.234,50' })
        $context = New-WriteContext -Records @($record) -Bound @{ ReportDirectory = $reports } -SourceFields @('Title', 'Due', 'Amount')
        $path = Write-FailedFile $context

        $reread = & (Get-Module SPListImport) { param($P) @(Read-ImportSourceRecord -Path $P -Format 'csv') } $path
        $reread.Count | Should -Be 1
        foreach ($name in 'Title', 'Due', 'Amount') { $reread[0].Fields[$name] | Should -Be $record.Fields[$name] }
    }

    It 'writes no file when every valid record was created' {
        $reports = Join-Path $TestDrive 'reports-c'
        $context = New-WriteContext -Records @(New-Record 2 'Created'; New-Record 3 'Invalid') -Bound @{ ReportDirectory = $reports }
        Write-FailedFile $context | Should -BeNullOrEmpty
        Test-Path $reports | Should -BeFalse
    }

    It 'writes no file in a dry run' {
        $reports = Join-Path $TestDrive 'reports-d'
        $context = New-WriteContext -Records @(New-Record 2 'Failed') -Bound @{ ReportDirectory = $reports } -DryRun
        Write-FailedFile $context | Should -BeNullOrEmpty
    }

    It 'never overwrites an existing file' {
        $reports = Join-Path $TestDrive 'reports-e'
        $context = New-WriteContext -Records @(New-Record 2 'Failed') -Bound @{ ReportDirectory = $reports }
        $first = Write-FailedFile $context
        # The same run again: the file exists and is not overwritten.
        { Write-FailedFile $context } | Should -Throw -ErrorId 'SPListImport.ReportFileExists*'
        # Another run gets its own run ID and file.
        $other = New-WriteContext -Records @(New-Record 2 'Failed') -Bound @{ ReportDirectory = $reports }
        $second = Write-FailedFile $other
        $second | Should -Not -Be $first
        @(Get-ChildItem $reports).Count | Should -Be 2
    }
}
