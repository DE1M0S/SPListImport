# Import resume (import-resume; change add-import-resume) with mocked PnP:
# every stage is real, from reading the CSV source to writing the report.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function New-Source([int] $Count, [string] $Name = 'projects.csv', [scriptblock] $Title = { "Project $_" }) {
        $path = Join-Path $TestDrive $Name
        $lines = @('Title') + @(1..$Count | ForEach-Object $Title)
        Set-Content -LiteralPath $path -Value $lines -Encoding utf8NoBOM
        $path
    }

    # Rewrites the statuses of a report: $Status is a scriptblock that gets
    # the record's position (1-based) and returns the status to store.
    function Set-ReportStatus([string] $Path, [scriptblock] $Status) {
        $model = Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -AsHashtable
        $n = 0
        foreach ($record in $model.records) {
            $n++
            $record.status = & $Status $n
            $record.itemId = if ($record.status -eq 'Created') { 1000 + $n } else { $null }
        }
        $model.run.mode = 'Execute'
        Set-Content -LiteralPath $Path -Value (ConvertTo-Json $model -Depth 20) -Encoding utf8NoBOM
    }

    function Invoke-DryRun([string] $Source, [hashtable] $Extra = @{}) {
        Import-SPListData -Path $Source -SiteUrl $script:siteUrl -List 'Projects' -ReportDirectory $script:reports @Extra 6>$null
    }

    function Get-Report([string] $Path) { Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json }

    # The values of every item the importer asked SharePoint to create.
    function Get-WrittenValue { @(Get-PnPMockCall -Command 'Add-PnPListItem' | ForEach-Object { $_.Parameters['Values'] }) }
}

Describe 'Import resume' {
    BeforeEach {
        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Status' -Type 'Text'
        ) -CurrentConnection (New-PnPMockConnection -Url $script:siteUrl)
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
        Mock -ModuleName SPListImport Get-PnPListItem { }

        # Writes go through Register-PnPMock's Add-PnPListItem mock, which
        # records each call with its values. Each batch answers the calls
        # queued since the previous batch: a title that starts with 'FAIL'
        # gets HTTP 400, every other one is created.
        $script:Answered = 0
        $script:NextId = 0
        Mock -ModuleName SPListImport New-PnPBatch {
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            $calls = @(Get-PnPMockCall -Command 'Add-PnPListItem')
            for ($i = $script:Answered; $i -lt $calls.Count; $i++) {
                if ("$($calls[$i].Parameters['Values']['Title'])" -like 'FAIL*') {
                    [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::BadRequest
                        ResponseJson = '{"error":{"message":"The request was throttled."}}' }
                } else {
                    $script:NextId++
                    [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f $script:NextId) }
                }
            }
            $script:Answered = $calls.Count
        }
    }

    Describe 'Report contract for a resume (task 1.1)' {
        It 'holds the source name, hash and options, the target, and per record locator, status and item ID' {
            $source = New-Source 2
            $run = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $report = Get-Content -Raw $run.ReportPath | ConvertFrom-Json -AsHashtable
            $report.source.fileName | Should -Be 'projects.csv'
            $report.source.path | Should -Be $source
            $report.source.sha256 | Should -Be (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
            @($report.options.source.Keys | Sort-Object) | Should -Be @('delimiter', 'encoding', 'format', 'headerRow', 'recordPath', 'worksheet')
            $report.target.siteUrl | Should -Be $siteUrl
            $report.target.list | Should -Be 'Projects'
            $report.records[0].locator.parts.line | Should -Be 2
            $report.records[0].status | Should -Be 'Created'
            $report.records[0].itemId | Should -Be 1
        }
    }

    Describe 'Resume parameters' {
        It '-ResumeFrom reaches the resume logic (no longer a reserved parameter)' {
            { Import-SPListData -ResumeFrom (Join-Path $TestDrive 'missing.report.json') -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.ResumeReportNotFound,*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'rejects a file that is not a run report' {
            $path = Join-Path $TestDrive 'other.json'
            '{"reportVersion": 1, "records": []}' | Set-Content -LiteralPath $path
            { Import-SPListData -ResumeFrom $path -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.ResumeReportInvalid,*' -ExpectedMessage '*missing: run, source, target, options*'
        }

        It 'rejects -IncludeUnknown without -ResumeFrom' {
            { Import-SPListData -Path (New-Source 1) -SiteUrl $siteUrl -List 'Projects' -IncludeUnknown -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.OptionInvalid,*' -ExpectedMessage '*-IncludeUnknown*-ResumeFrom*'
        }

        It 'rejects the profile key <Key>' -ForEach @(
            @{ Key = 'includeUnknown'; Json = '"options": { "includeUnknown": true }' }
            @{ Key = 'resumeFrom'; Json = '"resumeFrom": "./reports/r.report.json"' }
        ) {
            $path = Join-Path $TestDrive "profile-$Key.json"
            "{ `"schemaVersion`": 1, $Json }" | Set-Content -LiteralPath $path
            { Import-SPListData -ProfilePath $path -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.ProfileInvalid,*' -ExpectedMessage '*cannot start or steer a resume*'
        }
    }

    Describe 'Source and target checks' {
        BeforeEach {
            $script:source = New-Source 3
            $script:previous = (Invoke-DryRun $source).ReportPath
        }

        It 'stops before connecting when the source changed, and points to the failed-records file' {
            Clear-PnPMockCall
            Add-Content -LiteralPath $source -Value 'Project 4'
            $failed = $previous -replace '\.report\.json$', '.failed.csv'
            'Locator,Status,IssueCodes,IssueMessages,Title' | Set-Content -LiteralPath $failed
            { Import-SPListData -ResumeFrom $previous -ReportDirectory $reports -Execute -Confirm:$false } |
                Should -Throw -ErrorId 'SPListImport.ResumeSourceChanged,*' -ExpectedMessage "*changed*$failed*"
            @(Get-PnPMockCall).Count | Should -Be 0   # no PnP call at all, not even reading the list
        }

        It 'stops before writing when another list is given, naming both lists' {
            { Import-SPListData -ResumeFrom $previous -List 'Projects-Archive' -ReportDirectory $reports -Execute -Confirm:$false } |
                Should -Throw -ErrorId 'SPListImport.ResumeTargetMismatch,*' -ExpectedMessage "*'Projects'*'Projects-Archive'*"
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'stops when another site is given' {
            { Import-SPListData -ResumeFrom $previous -SiteUrl 'https://contoso.sharepoint.com/sites/Archive' -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.ResumeTargetMismatch,*' -ExpectedMessage '*sites/Projects*sites/Archive*'
        }

        It 'refuses a changed source option and names it' {
            { Import-SPListData -ResumeFrom $previous -Delimiter ';' -ReportDirectory $reports } |
                Should -Throw -ErrorId 'SPListImport.ResumeOptionNotAllowed,*' -ExpectedMessage '*delimiter*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'accepts the same source, site and list given again, a moved file with the same content, and other non-source options' {
            $moved = Join-Path $TestDrive 'moved.csv'
            Copy-Item -LiteralPath $source -Destination $moved
            $result = Import-SPListData -ResumeFrom $previous -Path $moved -SiteUrl "$siteUrl/" -List 'Projects' `
                -BatchSize 5 -Culture 'de-DE' -ReportDirectory $reports 6>$null
            $result.IsDryRun | Should -BeTrue
            $result.Valid | Should -Be 3
            $options = (Get-Report $result.ReportPath).options.options
            $options.batchSize | Should -Be 5
            $options.culture | Should -Be 'de-DE'
        }

        It 'takes the source, site and list from the report when none is given' {
            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports 6>$null
            $result.Source | Should -Be $source
            $result.List | Should -Be 'Projects'
            $result.ResumedFrom | Should -Be ((Get-Report $previous).run.id)
        }
    }

    Describe 'Record selection' {
        It 'processes only the 300 Failed and not attempted records of 1000 and writes none of the 700 created' {
            $source = New-Source 1000
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { param($n) if ($n -le 700) { 'Created' } elseif ($n -le 980) { 'Failed' } else { 'NotProcessed' } }

            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $result.Created | Should -Be 300
            $result.Total | Should -Be 300
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 300 -Exactly
            @(Get-WrittenValue | Where-Object { [int] ($_['Title'] -replace '\D') -le 700 }).Count | Should -Be 0

            $report = Get-Report $result.ReportPath
            $report.resume.previousRunId | Should -Be (Get-Report $previous).run.id
            $report.resume.previousReport | Should -Be $previous
            $report.resume.selected | Should -Be 300
            $report.resume.skippedCreated | Should -Be 700
            $report.notes | Should -Contain "Resumed from run $($report.resume.previousRunId): 700 record(s) created by that run were skipped."
            Test-Json -Json (Get-Content -Raw $result.ReportPath) -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
        }

        It 'validates Invalid records again' {
            $source = New-Source 2
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { param($n) if ($n -eq 1) { 'Created' } else { 'Invalid' } }
            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports 6>$null
            $result.Valid | Should -Be 1
        }

        It 'processes nothing and does not connect when every record was created' {
            $source = New-Source 3
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { 'Created' }
            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $result.Total | Should -Be 0
            $result.Created | Should -Be 0
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
            (Get-Report $result.ReportPath).notes | Should -Contain 'Nothing remains to import.'
        }

        It 'excludes 100 Unknown records by default and lists them as excluded pending verification' {
            $source = New-Source 150
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { param($n) if ($n -le 100) { 'Unknown' } else { 'Failed' } }

            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $result.Created | Should -Be 50
            $result.Unknown | Should -Be 100
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 50 -Exactly

            $report = Get-Report $result.ReportPath
            $report.resume.excludedUnknown | Should -Be 100
            $unknown = @($report.records | Where-Object status -EQ 'Unknown')
            $unknown.Count | Should -Be 100
            @($unknown.issues.code | Sort-Object -Unique) | Should -Be @('resume-unknown-excluded')
            $report.notes -join ' ' | Should -BeLike '*100 record(s) were excluded pending verification*-IncludeUnknown*'
        }

        It 'processes the Unknown records like Failed ones with -IncludeUnknown and says so in the confirmation' {
            $source = New-Source 150
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { param($n) if ($n -le 100) { 'Unknown' } else { 'Failed' } }

            $verbose = Import-SPListData -ResumeFrom $previous -IncludeUnknown -ReportDirectory $reports -Execute -Confirm:$false -Verbose 4>&1 6>$null
            $result = $verbose | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }
            $result.Created | Should -Be 150
            $result.Unknown | Should -Be 0
            ($verbose | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message -join "`n" |
                Should -BeLike '*Create 150 list item(s) (resuming run*100 record(s) with the earlier outcome Unknown are included*'
        }

        It 'is a dry run without -Execute and reports the records it would write' {
            $source = New-Source 4
            $previous = (Invoke-DryRun $source).ReportPath
            Set-ReportStatus $previous { param($n) if ($n -le 2) { 'Created' } else { 'Failed' } }
            $result = Import-SPListData -ResumeFrom $previous -ReportDirectory $reports 6>$null
            $result.IsDryRun | Should -BeTrue
            $result.Valid | Should -Be 2
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
            @((Get-Report $result.ReportPath).records.locator.parts.line) | Should -Be @(4, 5)
        }

        It 'never re-creates records when resuming from a resumed run' {
            $source = New-Source 6 -Title { if ($_ -in 3, 5) { "FAIL $_" } else { "Project $_" } }
            $first = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $first.Created | Should -Be 4
            $first.Failed | Should -Be 2

            # The failures were transient: the same file now writes fine. The
            # second run's report lists only the two records it processed.
            Mock -ModuleName SPListImport Invoke-PnPBatch {
                $calls = @(Get-PnPMockCall -Command 'Add-PnPListItem')
                for ($i = $script:Answered; $i -lt $calls.Count; $i++) {
                    $script:NextId++
                    [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f $script:NextId) }
                }
                $script:Answered = $calls.Count
            }
            $second = Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $second.Created | Should -Be 2
            $third = Import-SPListData -ResumeFrom $second.ReportPath -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $third.Total | Should -Be 0
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 8 -Exactly   # 6 in the first run, 2 in the second
        }
    }

    Describe 'Re-import of a failed-records file (task 3.1)' {
        It 'ignores the metadata columns, also with a Status field in the list, and imports the corrected records' {
            $source = Join-Path $TestDrive 'tasks.csv'
            @('Title,Status', 'Kickoff,Open', 'FAIL review,Open', 'FAIL launch,Done') | Set-Content -LiteralPath $source -Encoding utf8NoBOM
            $first = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $first.Failed | Should -Be 2
            $first.FailedRecordsPath | Should -Exist
            $header = (Get-Content -LiteralPath $first.FailedRecordsPath -TotalCount 1).TrimStart([char] 0xFEFF)
            $header | Should -Be 'Locator,Status,IssueCodes,IssueMessages,Title,Status (source)'

            # The user corrects the two rows.
            (Get-Content -Raw -LiteralPath $first.FailedRecordsPath) -replace 'FAIL ', '' |
                Set-Content -LiteralPath $first.FailedRecordsPath -NoNewline
            $before = @(Get-WrittenValue).Count
            $second = Import-SPListData -Path $first.FailedRecordsPath -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $second.Created | Should -Be 2
            $written = @(Get-WrittenValue | Select-Object -Skip $before)
            @($written | ForEach-Object { $_['Title'] }) | Should -Be @('review', 'launch')
            @($written | ForEach-Object { $_['Status'] }) | Should -Be @('Open', 'Done')
            foreach ($values in $written) {
                @($values.Keys | Sort-Object) | Should -Be @('Status', 'Title')
            }
            $report = Get-Content -Raw $second.ReportPath | ConvertFrom-Json
            @($report.records.issues.code) | Should -Not -Contain 'mapping-unmapped-source-field'
        }

        It 'treats a workbook saved from the failed-records file the same way' {
            $path = Join-Path $TestDrive 'failed.xlsx'
            [pscustomobject][ordered]@{ Locator = 'tasks.csv, row 3'; Status = 'Failed'; IssueCodes = 'write-failed'; IssueMessages = 'throttled'; Title = 'review' } |
                Export-Excel -Path $path
            $result = Import-SPListData -Path $path -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports 6>$null
            $result.Valid | Should -Be 1
            $mapped = & (Get-Module SPListImport) { param($p) Test-ImportFailedRecordSource -FieldName $p } @('Locator', 'Status', 'IssueCodes', 'IssueMessages', 'Title')
            $mapped | Should -BeTrue
        }

        It 'does not treat an ordinary source with a Status column as a failed-records file' {
            & (Get-Module SPListImport) { Test-ImportFailedRecordSource -FieldName @('Title', 'Status') } | Should -BeFalse
            & (Get-Module SPListImport) { Test-ImportFailedRecordSource -FieldName @('locator', 'Status', 'IssueCodes', 'IssueMessages') } | Should -BeFalse
        }
    }
    Describe 'Write modes (add-upsert)' {
        It 'resumes an upsert as an upsert and processes only the failed records' {
            $source = New-Source 55
            $first = Invoke-DryRun $source @{ WriteMode = 'upsert'; KeyFields = @('Title') }
            Set-ReportStatus $first.ReportPath { param($n) if ($n -le 40) { 'Updated' } elseif ($n -le 50) { 'Unchanged' } else { 'Failed' } }

            $output = @(Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports 6>&1)
            $result = $output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }
            $result.WriteMode | Should -Be 'upsert'
            $result.Total | Should -Be 5
            $report = Get-Report $result.ReportPath
            $report.options.options.writeMode | Should -Be 'upsert'
            @($report.options.options.keyFields) | Should -Be @('Title')
            $report.resume.skippedUpdated | Should -Be 50
            $report.resume.selected | Should -Be 5
            "$(($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] -and "$($_.MessageData)" -like 'Resuming*' }).MessageData)" |
                Should -BeLike '*50 updated or unchanged record(s) skipped.'
        }

        It 'stops before connecting when -WriteMode differs from the earlier run' {
            $source = New-Source 3
            $first = Invoke-DryRun $source @{ WriteMode = 'upsert'; KeyFields = @('Title') }
            { Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports -WriteMode insert 6>$null } |
                Should -Throw -ErrorId 'SPListImport.ResumeOptionNotAllowed*' -ExpectedMessage "*writeMode (now 'insert', in run * 'upsert')*"
            Should -Invoke -ModuleName SPListImport Get-PnPField -Times 1 -Exactly -Scope It   # the first run only
        }

        It 'stops when -KeyFields differs from the earlier run' {
            $source = New-Source 3
            $first = Invoke-DryRun $source @{ WriteMode = 'upsert'; KeyFields = @('Title') }
            { Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports -KeyFields Status 6>$null } |
                Should -Throw -ErrorId 'SPListImport.ResumeOptionNotAllowed*' -ExpectedMessage "*keyFields (now 'Status'*"
        }

        It 'still resumes a version 1 report, as an insert run' {
            $source = New-Source 4
            $first = Invoke-DryRun $source
            Set-ReportStatus $first.ReportPath { param($n) if ($n -le 2) { 'Created' } else { 'Failed' } }
            $model = Get-Content -Raw -LiteralPath $first.ReportPath | ConvertFrom-Json -AsHashtable
            $model.reportVersion = 1
            $model.options.options.Remove('writeMode'); $model.options.options.Remove('keyFields')
            Set-Content -LiteralPath $first.ReportPath -Value (ConvertTo-Json $model -Depth 20) -Encoding utf8NoBOM

            $result = Import-SPListData -ResumeFrom $first.ReportPath -ReportDirectory $reports -Execute -Confirm:$false 6>$null
            $result.WriteMode | Should -Be 'insert'
            $result.Created | Should -Be 2
        }
    }
}
