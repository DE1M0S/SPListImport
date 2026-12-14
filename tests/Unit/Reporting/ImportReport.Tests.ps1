# Import reporting (add-import-reporting): report model, run IDs, JSON/CSV/XLSX
# renderers, privacy, journal and abort safety, location and logging.
# Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:schemaPath = Join-Path $RepoRoot 'schemas/import-report.schema.json'
    $script:schemaText = Get-Content -Raw -LiteralPath $schemaPath
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'

    function Test-ReportJson([string] $Json) { Test-Json -Json $Json -Schema $schemaText -ErrorAction SilentlyContinue }

    function New-Rec {
        param([int] $Line, [string] $Status, [System.Collections.Specialized.OrderedDictionary] $Fields = [ordered]@{ Title = "Item $Line" }, $ItemId = $null)
        $record = & (Get-Module SPListImport) { param($L, $F) New-SourceRecord -Source 'tasks.csv' -Display "tasks.csv, line $L" -Parts @{ line = $L } -Fields $F } $Line $Fields
        $record.Status = if ($Status) { $Status } else { $null }
        $record.ItemId = $ItemId
        $record
    }

    function Add-Issue($Record, [string] $Code, [string] $Message = 'Something is wrong.', [string] $Field, [string] $Severity = 'Error', $Value) {
        & (Get-Module SPListImport) {
            param($R, $C, $M, $F, $S, $V)
            Add-SourceRecordIssue -Record $R -Code $C -Message $M -Field $F -Severity $S -Value $V
        } $Record $Code $Message $Field $Severity $Value
    }

    function New-ReportContext {
        param([object[]] $Records, [hashtable] $Bound = @{}, [switch] $Execute, [string] $Directory = (Join-Path $TestDrive 'reports'))
        $source = Join-Path $TestDrive 'tasks.csv'
        if (-not (Test-Path $source)) { "Title`nKickoff" | Set-Content -LiteralPath $source }
        $options = & (Get-Module SPListImport) {
            param($O) Get-ImportOption -BoundParameters $O
        } (@{ SiteUrl = $siteUrl; List = 'Tasks'; Path = $source; ReportDirectory = $Directory } + $Bound)
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($record in $Records) { $list.Add($record) }
        @{
            Options = $options; Records = $list; IsDryRun = -not $Execute; Format = 'csv'; AuthenticationMethod = 'Interactive'
            Mapping = [pscustomobject]@{ Rows = @([pscustomobject]@{ SourceField = 'Contact'; TargetInternalName = 'ContactText' }) }
            SourceFields = @('Title', 'Contact')
        }
    }

    function InReport([scriptblock] $Script, [object[]] $Arguments = @()) {
        & (Get-Module SPListImport) $Script @Arguments
    }

    function Get-Model($Context, [string] $Status = 'Completed', [string] $Reason) {
        InReport { param($C, $S, $R) New-ImportReportModel -Context $C -Status $S -AbortReason $R } $Context, $Status, $Reason
    }

    function Write-Report($Context) {
        InReport { param($C) Write-ImportReport -Context $C } @(, $Context) 6>$null
    }

    function Get-MixedRecords {
        $records = @(
            New-Rec 2 'Created' -ItemId 342
            New-Rec 3 'Empty'
            New-Rec 4 'Invalid'
            New-Rec 5 'Failed'
            New-Rec 6 'Unknown'
            New-Rec 7 'Created' -ItemId 343
        )
        Add-Issue $records[2] 'choice-value-not-allowed' "The value is not one of the field's choices." -Field 'Status'
        Add-Issue $records[3] 'write-failed' 'SharePoint did not create the item: bad request'
        Add-Issue $records[4] 'write-outcome-unknown' 'It is not known whether the item was created.' -Severity Warning
        $records
    }
}

Describe 'Report schema' {
    BeforeAll {
        $script:sample = @'
{
  "reportVersion": 1,
  "run": { "id": "20261209T143012Z-7f3a", "mode": "Execute", "status": "Completed", "abortReason": null,
           "startedUtc": "2026-12-09T14:30:12.000Z", "endedUtc": "2026-12-09T14:31:40.250Z", "toolVersion": "0.1.0" },
  "source": { "fileName": "projects.xlsx", "path": "/home/user/projects.xlsx", "sha256": "0000000000000000000000000000000000000000000000000000000000000000", "format": "xlsx" },
  "target": { "siteUrl": "https://contoso.sharepoint.com/sites/pmo", "list": "Projects" },
  "options": { "authenticationMethod": "Interactive", "source": {}, "mapping": {}, "options": {}, "run": {} },
  "counts": { "read": 2, "empty": 0, "invalid": 1, "valid": 0, "created": 1, "failed": 0, "unknown": 0, "notProcessed": 0 },
  "usersAdded": [],
  "notes": [],
  "records": [
    { "locator": { "display": "projects.xlsx, worksheet Import, row 17", "parts": { "worksheet": "Import", "row": 17 } },
      "status": "Created", "itemId": 342, "issues": [] },
    { "locator": { "display": "projects.xlsx, worksheet Import, row 18", "parts": { "worksheet": "Import", "row": 18 } },
      "status": "Invalid", "itemId": null,
      "issues": [ { "severity": "Error", "code": "choice-value-not-allowed", "field": "Status", "message": "The value is not one of the field's choices." } ] }
  ]
}
'@
    }

    It 'accepts a valid hand-written report' {
        Test-ReportJson $sample | Should -BeTrue
    }

    It 'rejects a report without counts' {
        $report = $sample | ConvertFrom-Json -AsHashtable
        $report.Remove('counts')
        Test-ReportJson ($report | ConvertTo-Json -Depth 20) | Should -BeFalse
    }

    It 'rejects an unknown record status' {
        $report = $sample | ConvertFrom-Json -AsHashtable
        $report.records[1].status = 'Skipped'
        Test-ReportJson ($report | ConvertTo-Json -Depth 20) | Should -BeFalse
    }

    It 'accepts a version 2 report with updates, and rejects one without the update counts or with an Updated record without item ID' {
        $report = $sample | ConvertFrom-Json -AsHashtable
        $report.reportVersion = 2
        $report.counts.unchanged = 0
        $report.counts.updated = 1
        $report.counts.read = 3
        $report.records += @{ locator = @{ display = 'projects.xlsx, worksheet Import, row 19'; parts = @{ row = 19 } }
            status = 'Updated'; action = 'Update'; itemId = 17; changedFields = @('Status'); issues = @() }
        Test-ReportJson ($report | ConvertTo-Json -Depth 20) | Should -BeTrue

        $noCounts = $report.Clone(); $noCounts.counts = $report.counts.Clone(); $noCounts.counts.Remove('updated')
        Test-ReportJson ($noCounts | ConvertTo-Json -Depth 20) | Should -BeFalse
        $report.records[2].itemId = $null
        Test-ReportJson ($report | ConvertTo-Json -Depth 20) | Should -BeFalse
    }

    It 'rejects an issue without a code' {
        $report = $sample | ConvertFrom-Json -AsHashtable
        $report.records[1].issues[0].Remove('code')
        Test-ReportJson ($report | ConvertTo-Json -Depth 20) | Should -BeFalse
    }
}

Describe 'Report model' {
    It 'counts every status, lists non-empty records only, and the counts add up to the records read' {
        $model = Get-Model (New-ReportContext -Records (Get-MixedRecords) -Execute)

        $model.counts.read | Should -Be 6
        $model.counts.empty | Should -Be 1
        $model.counts.invalid | Should -Be 1
        $model.counts.created | Should -Be 2
        $model.counts.failed | Should -Be 1
        $model.counts.unknown | Should -Be 1
        $model.counts.notProcessed | Should -Be 0
        $sum = 0; foreach ($key in 'empty', 'invalid', 'valid', 'created', 'failed', 'unknown', 'notProcessed') { $sum += $model.counts[$key] }
        $sum | Should -Be $model.counts.read
        $model.records.Count | Should -Be 5
        $model.records[0].locator.display | Should -Be 'tasks.csv, line 2'
        $model.records[0].locator.parts.line | Should -Be 2
        $model.records[0].itemId | Should -Be 342
        $model.records[1].issues[0].code | Should -Be 'choice-value-not-allowed'
        $model.records[1].issues[0].field | Should -Be 'Status'
        $model.records[1].issues[0].severity | Should -Be 'Error'
    }

    It 'counts records still Valid after a real import, and records without a status, as not processed' {
        $model = Get-Model (New-ReportContext -Records @((New-Rec 2 'Created' -ItemId 5), (New-Rec 3 'Valid'), (New-Rec 4 $null)) -Execute) -Status Aborted -Reason 'Connection lost.'
        $model.counts.notProcessed | Should -Be 2
        @($model.records.status) | Should -Be @('Created', 'NotProcessed', 'NotProcessed')
        $model.run.status | Should -Be 'Aborted'
        $model.run.abortReason | Should -Be 'Connection lost.'
        $model.notes | Should -Contain 'The run aborted: 2 record(s) were not processed.'
    }

    It 'keeps Valid in a dry run' {
        $model = Get-Model (New-ReportContext -Records @((New-Rec 2 'Valid'), (New-Rec 3 'Invalid')))
        $model.run.mode | Should -Be 'DryRun'
        $model.counts.valid | Should -Be 1
        $model.counts.notProcessed | Should -Be 0
    }

    It 'records the run metadata: source hash, target, mode, UTC times, tool version' {
        $context = New-ReportContext -Records @(New-Rec 2 'Created' -ItemId 1) -Execute
        $model = Get-Model $context
        $source = Join-Path $TestDrive 'tasks.csv'
        $model.source.fileName | Should -Be 'tasks.csv'
        $model.source.path | Should -Be $source
        $model.source.sha256 | Should -Be (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
        $model.target.siteUrl | Should -Be $siteUrl
        $model.target.list | Should -Be 'Tasks'
        $model.run.mode | Should -Be 'Execute'
        $model.run.startedUtc | Should -Match 'Z$'
        $model.run.endedUtc | Should -Match 'Z$'
        $model.run.toolVersion | Should -Be (Get-Module SPListImport).Version.ToString()
        $model.options.authenticationMethod | Should -Be 'Interactive'
    }

    It 'notes person values matched by display name with both counts and no name' {
        $context = New-ReportContext -Records @((New-Rec 2 'Valid'), (New-Rec 3 'Valid'))
        $context.DisplayNameMatches = [pscustomobject]@{ Values = 2600; DistinctNames = 410 }
        $model = Get-Model $context
        $model.displayNameMatches.values | Should -Be 2600
        $model.displayNameMatches.distinctNames | Should -Be 410
        $model.notes | Should -Contain '2600 person value(s) were matched by display name (410 distinct name(s)); check them before a real import.'
        $keys = [string[]] @($model.Keys)
        [array]::IndexOf($keys, 'displayNameMatches') | Should -BeLessThan ([array]::IndexOf($keys, 'notes'))
        $directory = Join-Path $TestDrive "names-$([guid]::NewGuid().ToString('N'))"
        $context.Options = (New-ReportContext -Records @() -Directory $directory).Options
        Test-Json -Json (Get-Content -Raw -LiteralPath (Write-Report $context)) -SchemaFile $schemaPath | Should -BeTrue
    }

    It 'has no display name section or note when nothing matched by display name' {
        foreach ($matches in $null, [pscustomobject]@{ Values = 0; DistinctNames = 0 }) {
            $context = New-ReportContext -Records @(New-Rec 2 'Valid')
            $context.DisplayNameMatches = $matches
            $model = Get-Model $context
            $model.Contains('displayNameMatches') | Should -BeFalse
            $model.notes | Should -Not -BeLike '*display name*'
        }
    }
}

Describe 'Run ID and report files' {
    It 'gives two runs in the same second different run IDs' {
        $now = [datetime]::UtcNow
        $ids = InReport { param($T) 1..20 | ForEach-Object { New-ImportRunId -StartedUtc $T } } $now
        @($ids | Sort-Object -Unique).Count | Should -BeGreaterThan 15
        $ids[0] | Should -Match '^\d{8}T\d{6}Z-[0-9a-f]{4}$'
        $ids[0].Substring(0, 16) | Should -Be $now.ToString("yyyyMMdd'T'HHmmss'Z'")
    }

    It 'never overwrites an existing file: the run takes a new suffix instead' {
        $directory = Join-Path $TestDrive 'collide'
        $first = New-ReportContext -Records @(New-Rec 2 'Valid') -Directory $directory
        InReport { param($C) Initialize-ImportRunIdentity -Context $C } @(, $first)
        $taken = $first.RunId
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        'occupied' | Set-Content -LiteralPath (Join-Path $directory "$taken.report.json")

        $path = Write-Report $first
        $first.RunId | Should -Not -Be $taken
        $path | Should -Be (Join-Path $directory "$($first.RunId).report.json")
        Get-Content -Raw (Join-Path $directory "$taken.report.json") | Should -Be "occupied$([Environment]::NewLine)"
        (Get-Content -Raw $path | ConvertFrom-Json).run.id | Should -Be $first.RunId
    }

    It 'fails loudly when a later file of the same run exists' {
        $directory = Join-Path $TestDrive 'collide-later'
        $context = New-ReportContext -Records @(New-Rec 2 'Valid') -Directory $directory
        InReport { param($C) Initialize-ImportRunIdentity -Context $C } @(, $context)
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        'occupied' | Set-Content -LiteralPath (Join-Path $directory "$($context.RunId).issues.csv")
        { Write-Report $context } | Should -Throw -ErrorId 'SPListImport.ReportFileExists*'
        Get-Content -Raw (Join-Path $directory "$($context.RunId).issues.csv") | Should -Be "occupied$([Environment]::NewLine)"
    }
}

Describe 'Renderers' {
    It 'writes a JSON report that validates against the schema for <Name>' -ForEach @(
        @{ Name = 'a dry run'; Execute = $false; Status = 'Completed' }
        @{ Name = 'a real import'; Execute = $true; Status = 'Completed' }
        @{ Name = 'an aborted run'; Execute = $true; Status = 'Aborted' }
    ) {
        $directory = Join-Path $TestDrive "json-$([guid]::NewGuid().ToString('N'))"
        $context = New-ReportContext -Records (Get-MixedRecords) -Execute:$Execute -Directory $directory
        if ($Status -eq 'Aborted') { $context.RunStatus = 'Aborted'; $context.AbortReason = 'The connection was lost.' }
        $path = Write-Report $context
        $json = Get-Content -Raw -LiteralPath $path
        Test-Json -Json $json -SchemaFile $schemaPath | Should -BeTrue
        ($json | ConvertFrom-Json).run.status | Should -Be $Status
        @($context.ReportFiles | ForEach-Object { Split-Path $_ -Leaf }) | Should -Be @(
            "$($context.RunId).report.json", "$($context.RunId).records.csv", "$($context.RunId).issues.csv")
    }

    It 'writes the records and issues CSVs: BOM, comma, header, RFC 4180 quoting' {
        $records = @((New-Rec 2 'Invalid'), (New-Rec 3 'Created' -ItemId 77))
        Add-Issue $records[0] 'text-too-long' 'Too long, "really" too long.' -Field 'Title'
        Add-Issue $records[0] 'possible-duplicate' 'Maybe a duplicate.' -Severity Warning
        $directory = Join-Path $TestDrive 'csv'
        $context = New-ReportContext -Records $records -Execute -Directory $directory
        $null = Write-Report $context

        $recordsPath = Join-Path $directory "$($context.RunId).records.csv"
        $issuesPath = Join-Path $directory "$($context.RunId).issues.csv"
        foreach ($path in $recordsPath, $issuesPath) {
            [System.IO.File]::ReadAllBytes($path)[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        }
        $raw = [System.IO.File]::ReadAllText($issuesPath)
        $raw | Should -BeLike '*"Too long, ""really"" too long."*'
        ($raw -split "`r`n")[0] | Should -Be 'RunId,Locator,Severity,Code,Field,Message'

        $rows = @(Import-Csv -LiteralPath $recordsPath)
        @($rows[0].PSObject.Properties.Name) | Should -Be @('RunId', 'Locator', 'Status', 'ItemId', 'ChangedFields', 'IssueCodes', 'FirstErrorMessage')
        $rows[0].RunId | Should -Be $context.RunId
        $rows[0].IssueCodes | Should -Be 'text-too-long;possible-duplicate'
        $rows[0].FirstErrorMessage | Should -Be 'Too long, "really" too long.'
        $rows[1].ItemId | Should -Be '77'
        $issues = @(Import-Csv -LiteralPath $issuesPath)
        $issues.Count | Should -Be 2
        $issues[0].Message | Should -Be 'Too long, "really" too long.'
        $issues[1].Severity | Should -Be 'Warning'
    }

    It 'writes the issues CSV with a header row when there are no issues' {
        $directory = Join-Path $TestDrive 'csv-empty'
        $context = New-ReportContext -Records @(New-Rec 2 'Valid') -Directory $directory
        $null = Write-Report $context
        [System.IO.File]::ReadAllText((Join-Path $directory "$($context.RunId).issues.csv")) | Should -Be "$([char]0xFEFF)RunId,Locator,Severity,Code,Field,Message`r`n"
    }

    It 'lists exactly the Failed and Unknown records in the failed CSV, and writes none without them' {
        $directory = Join-Path $TestDrive 'failed'
        $context = New-ReportContext -Records (Get-MixedRecords) -Execute -Directory $directory
        $context.FailedRecordsPath = InReport { param($C) Write-ImportFailedRecord -Context $C } @(, $context)
        $null = Write-Report $context
        $context.FailedRecordsPath | Should -Be (Join-Path $directory "$($context.RunId).failed.csv")
        $rows = @(Import-Csv -LiteralPath $context.FailedRecordsPath)
        @($rows.Locator) | Should -Be @('tasks.csv, line 5', 'tasks.csv, line 6')
        @($rows.Status) | Should -Be @('Failed', 'Unknown')

        $clean = New-ReportContext -Records @(New-Rec 2 'Created' -ItemId 1) -Execute -Directory $directory
        InReport { param($C) Write-ImportFailedRecord -Context $C } @(, $clean) | Should -BeNullOrEmpty
        $null = Write-Report $clean
        Test-Path (Join-Path $directory "$($clean.RunId).failed.csv") | Should -BeFalse
    }

    It 'writes the XLSX workbook only on request, with Summary, Records and Issues sheets and header rows' {
        $directory = Join-Path $TestDrive 'xlsx'
        $plain = New-ReportContext -Records (Get-MixedRecords) -Execute -Directory $directory
        $null = Write-Report $plain
        Test-Path (Join-Path $directory "$($plain.RunId).report.xlsx") | Should -BeFalse

        $context = New-ReportContext -Records (Get-MixedRecords) -Execute -Directory $directory -Bound @{ XlsxReport = $true }
        $null = Write-Report $context
        $path = Join-Path $directory "$($context.RunId).report.xlsx"
        $context.ReportFiles | Should -Contain $path
        $package = Open-ExcelPackage -Path $path
        try {
            @($package.Workbook.Worksheets | ForEach-Object Name) | Should -Be @('Summary', 'Records', 'Issues')
            $records = $package.Workbook.Worksheets['Records']
            @(1..7 | ForEach-Object { $records.Cells[1, $_].Value }) | Should -Be @('RunId', 'Locator', 'Status', 'ItemId', 'ChangedFields', 'IssueCodes', 'FirstErrorMessage')
            $records.Cells[2, 3].Value | Should -Be 'Created'
            $records.AutoFilterAddress | Should -Not -BeNullOrEmpty
            $issues = $package.Workbook.Worksheets['Issues']
            @(1..6 | ForEach-Object { $issues.Cells[1, $_].Value }) | Should -Be @('RunId', 'Locator', 'Severity', 'Code', 'Field', 'Message')
            $summary = $package.Workbook.Worksheets['Summary']
            $summary.Cells[1, 1].Value | Should -Be 'Item'
            $summary.Cells[2, 2].Value | Should -Be $context.RunId
        } finally {
            Close-ExcelPackage $package -NoSave
        }
    }
}

Describe 'Privacy and secrets' {
    BeforeAll {
        function New-PrivacyContext([hashtable] $Bound = @{}) {
            $record = New-Rec 2 'Invalid' -Fields ([ordered]@{ Title = 'Kickoff'; Contact = 'adele.vance@contoso.example.com' })
            Add-Issue $record 'text-too-long' "The value for the field 'ContactText' has 31 characters; the maximum is 10." -Field 'ContactText' -Value 'adele.vance@contoso.example.com'
            $valid = New-Rec 3 'Valid' -Fields ([ordered]@{ Title = 'Review'; Contact = 'megan.bowen@contoso.example.com' })
            New-ReportContext -Records @($record, $valid) -Bound $Bound -Directory (Join-Path $TestDrive "privacy-$([guid]::NewGuid().ToString('N'))")
        }
        function Get-ReportText($Context) { ($Context.ReportFiles | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n" }
    }

    It 'contains no source values by default' {
        $context = New-PrivacyContext
        $null = Write-Report $context
        $text = Get-ReportText $context
        $text | Should -Not -BeLike '*@contoso.example.com*'
        $text | Should -Not -BeLike '*sourceValue*'
    }

    It 'adds the source value of the issue field, and nothing else, when values are opted in' {
        $context = New-PrivacyContext @{ IncludeValuesInReport = $true; XlsxReport = $true }
        $null = Write-Report $context
        $json = Get-Content -Raw -LiteralPath $context.ReportFiles[0] | ConvertFrom-Json
        $json.records[0].issues[0].sourceValue | Should -Be 'adele.vance@contoso.example.com'
        (Get-ReportText $context) | Should -Not -BeLike '*megan.bowen*'
        (Import-Csv -LiteralPath $context.ReportFiles[2])[0].SourceValue | Should -Be 'adele.vance@contoso.example.com'
        Test-Json -Json (Get-Content -Raw -LiteralPath $context.ReportFiles[0]) -SchemaFile $schemaPath | Should -BeTrue
    }

    It 'never renders connection settings: a client secret in the options appears in no file' {
        $secret = 'FICTIONAL-CLIENT-SECRET-7x9'
        $context = New-PrivacyContext @{ XlsxReport = $true }
        # Simulate secret-bearing connection settings in the effective options.
        $options = InReport { param($O) Get-ImportOption -BoundParameters $O } @{ SiteUrl = $siteUrl; List = 'Tasks'; Path = (Join-Path $TestDrive 'tasks.csv'); ReportDirectory = $context.Options.run.reportDirectory; XlsxReport = $true }
        $mutable = $options | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
        $mutable.connection.clientSecret = $secret
        $mutable.connection.certificatePassword = $secret
        $context.Options = $mutable
        $null = Write-Report $context
        $context.ReportFiles.Count | Should -Be 4
        foreach ($file in $context.ReportFiles) {
            $content = if ($file -like '*.xlsx') {
                $package = Open-ExcelPackage -Path $file
                try { ($package.Workbook.Worksheets | ForEach-Object { $_.Cells.Value }) -join ' ' } finally { Close-ExcelPackage $package -NoSave }
            } else { [System.IO.File]::ReadAllText($file) }
            $content | Should -Not -BeLike "*$secret*"
        }
        (Get-Content -Raw $context.ReportFiles[0] | ConvertFrom-Json).options.PSObject.Properties.Name | Should -Not -Contain 'connection'
    }

    It 'writes neither the certificate password nor a token into any report file after a certificate login' {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text')
        InModuleScope SPListImport { $script:ImportConnectionCache.Clear() }
        $source = Join-Path $TestDrive 'cert.csv'
        "Title`nA" | Set-Content $source
        $secret = 'FICTIONAL-CERT-PASSWORD-42'
        $password = ConvertTo-SecureString $secret -AsPlainText -Force
        $directory = Join-Path $TestDrive 'cert-reports'

        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ClientId '00000000-0000-0000-0000-000000000001' `
            -Tenant 'contoso.onmicrosoft.com' -CertificatePath '/certs/app.pfx' -CertificatePassword $password `
            -ReportDirectory $directory -XlsxReport 6>$null 3>$null

        $result.ReportFiles.Count | Should -Be 4
        foreach ($file in Get-ChildItem $directory -File) {
            $content = if ($file.Extension -eq '.xlsx') {
                $package = Open-ExcelPackage -Path $file.FullName
                try { ($package.Workbook.Worksheets | ForEach-Object { $_.Cells.Value }) -join ' ' } finally { Close-ExcelPackage $package -NoSave }
            } else { [System.IO.File]::ReadAllText($file.FullName) }
            $content | Should -Not -BeLike "*$secret*"
            $content | Should -Not -Match '(?i)eyJ[a-z0-9_-]{10,}'
        }
        $json = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
        $json.options.authenticationMethod | Should -Not -BeNullOrEmpty
    }
}

Describe 'Unknown outcomes' {
    It 'never counts Unknown as Failed or Created, and the report warns about them' {
        $records = @((New-Rec 2 'Unknown'), (New-Rec 3 'Unknown'), (New-Rec 4 'Created' -ItemId 9))
        $model = Get-Model (New-ReportContext -Records $records -Execute)
        $model.counts.unknown | Should -Be 2
        $model.counts.failed | Should -Be 0
        $model.counts.created | Should -Be 1
        $model.notes | Should -Contain ('2 record(s) have the status Unknown: their items may or may not exist in the list. ' +
            'Check the list for them before any retry; they were not retried.')
    }
}

Describe 'Journal and aborted runs' {
    BeforeAll {
        function Register-RunMock {
            Register-PnPMock -Field @(
                New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
            Mock -ModuleName SPListImport Get-PnPListItem { }
            $script:NextId = 100
        }
        function New-Source([int] $Count) {
            $path = Join-Path $TestDrive "items-$Count.csv"
            @('Title') + @(1..$Count | ForEach-Object { "Item $_" }) | Set-Content -LiteralPath $path
            $path
        }
    }

    It 'renders an Aborted report with the reason, the created IDs and the not-processed count after 3 of 5 batches' {
        Register-RunMock
        $script:Chunks = 0
        Mock -ModuleName SPListImport Write-ImportRecordChunk {
            $script:Chunks++
            if ($script:Chunks -gt 3) { throw 'The connection to SharePoint was lost.' }
            foreach ($record in $Records) { $script:NextId++; $record.Status = 'Created'; $record.ItemId = $script:NextId }
        }
        $directory = Join-Path $TestDrive 'abort'
        { Import-SPListData -Path (New-Source 10) -SiteUrl $siteUrl -List 'Tasks' -Execute -Confirm:$false -BatchSize 2 -ReportDirectory $directory 6>$null 3>$null } |
            Should -Throw '*connection to SharePoint was lost*'

        $reportFile = @(Get-ChildItem $directory -Filter '*.report.json')
        $reportFile.Count | Should -Be 1
        $json = Get-Content -Raw $reportFile[0].FullName
        Test-Json -Json $json -SchemaFile $schemaPath | Should -BeTrue
        $report = $json | ConvertFrom-Json
        $report.run.status | Should -Be 'Aborted'
        $report.run.mode | Should -Be 'Execute'
        $report.run.abortReason | Should -Be 'The connection to SharePoint was lost.'
        $report.counts.created | Should -Be 6
        $report.counts.notProcessed | Should -Be 4
        @($report.records | Where-Object status -EQ 'Created' | ForEach-Object itemId) | Should -Be @(101..106)
        @(Get-ChildItem $directory -Filter '*.journal.jsonl').Count | Should -Be 0
    }

    It 'deletes the journal after a successful real import' {
        Register-RunMock
        $script:JournalSeen = 0
        Mock -ModuleName SPListImport Write-ImportRecordChunk {
            $script:JournalSeen = @(Get-ChildItem (Join-Path $TestDrive 'journal-ok') -Filter '*.journal.jsonl').Count
            foreach ($record in $Records) { $script:NextId++; $record.Status = 'Created'; $record.ItemId = $script:NextId }
        }
        $directory = Join-Path $TestDrive 'journal-ok'
        $result = Import-SPListData -Path (New-Source 3) -SiteUrl $siteUrl -List 'Tasks' -Execute -Confirm:$false -ReportDirectory $directory 6>$null 3>$null
        $result.Created | Should -Be 3
        $result.RunId | Should -Match '^\d{8}T\d{6}Z-[0-9a-f]{4}$'
        $script:JournalSeen | Should -BeGreaterThan 0
        @(Get-ChildItem $directory -Filter '*.journal.jsonl').Count | Should -Be 0
        @(Get-ChildItem $directory -Filter '*.report.json').Count | Should -Be 1
    }

    It 'renders a journal left behind by a crashed run as an Aborted report, then deletes it' {
        $directory = Join-Path $TestDrive 'leftover'
        $records = @((New-Rec 2 'Valid'), (New-Rec 3 'Valid'), (New-Rec 4 'Invalid'), (New-Rec 5 'Valid'))
        $crashed = New-ReportContext -Records $records -Execute -Directory $directory
        InReport {
            param($C)
            Start-ImportJournal -Context $C
            $C.Records[0].Status = 'Created'; $C.Records[0].ItemId = 501
            $C.Records[1].Status = 'Failed'
            Add-SourceRecordIssue -Record $C.Records[1] -Code 'write-failed' -Message 'SharePoint did not create the item.'
            Add-ImportJournalOutcome -Context $C -Records @($C.Records[0], $C.Records[1])
            # The process dies: the journal is closed but neither rendered nor deleted.
            Stop-ImportJournal -Context $C
        } @(, $crashed)
        $journal = Join-Path $directory "$($crashed.RunId).journal.jsonl"
        $journal | Should -Exist
        Add-Content -LiteralPath $journal -Value '{"i":3,"status":"Cre'   # torn last line

        $next = New-ReportContext -Records @() -Directory $directory
        $info = InReport { param($C) Complete-ImportLeftoverJournal -Context $C } @(, $next) 6>&1 3>$null
        $journal | Should -Not -Exist
        $path = Join-Path $directory "$($crashed.RunId).report.json"
        $info | ForEach-Object { "$_" } | Should -Contain "Report of the aborted run $($crashed.RunId): $path"
        $json = Get-Content -Raw $path
        Test-Json -Json $json -SchemaFile $schemaPath | Should -BeTrue
        $report = $json | ConvertFrom-Json
        $report.run.status | Should -Be 'Aborted'
        $report.run.abortReason | Should -BeLike '*stopped unexpectedly*'
        @($report.records.status) | Should -Be @('Created', 'Failed', 'Invalid', 'NotProcessed')
        $report.records[0].itemId | Should -Be 501
        $report.records[1].issues[0].code | Should -Be 'write-failed'
        $report.counts.notProcessed | Should -Be 1
        Test-Path (Join-Path $directory "$($crashed.RunId).records.csv") | Should -BeTrue
    }

    It 'skips a journal that another running import holds open' {
        $directory = Join-Path $TestDrive 'busy'
        $running = New-ReportContext -Records @(New-Rec 2 'Valid') -Execute -Directory $directory
        InReport { param($C) Start-ImportJournal -Context $C } @(, $running)
        try {
            $other = New-ReportContext -Records @() -Directory $directory
            InReport { param($C) Complete-ImportLeftoverJournal -Context $C } @(, $other) 6>$null 3>$null
            Join-Path $directory "$($running.RunId).journal.jsonl" | Should -Exist
            Test-Path (Join-Path $directory "$($running.RunId).report.json") | Should -BeFalse
        } finally {
            InReport { param($C) Stop-ImportJournal -Context $C -Delete } @(, $running)
        }
    }
}

Describe 'Location and logging' {
    BeforeAll {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text') -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
    }

    It 'writes to ./reports by default, creates it, and prints the report paths' {
        $work = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $work | Out-Null
        "Title`nA" | Set-Content (Join-Path $work 'a.csv')
        $saved = $global:PSDefaultParameterValues['Import-SPListData:ReportDirectory']
        $global:PSDefaultParameterValues.Remove('Import-SPListData:ReportDirectory')
        Push-Location $work
        try {
            $output = @(Import-SPListData -Path ./a.csv -SiteUrl $siteUrl -List 'Tasks' 6>&1 3>$null)
        } finally {
            Pop-Location
            $global:PSDefaultParameterValues['Import-SPListData:ReportDirectory'] = $saved
        }
        $result = $output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }
        $info = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$($_.MessageData)" })
        $result.ReportPath | Should -Be (Join-Path $work "reports/$($result.RunId).report.json")
        $result.ReportPath | Should -Exist
        foreach ($file in $result.ReportFiles) { $info | Should -Contain "Report file: $file" }
        $info | Where-Object { $_ -like 'Report (DryRun, Completed): 1 read*' } | Should -Not -BeNullOrEmpty
    }

    It 'prints no summary with -InformationAction SilentlyContinue but still writes the report' {
        $source = Join-Path $TestDrive 'quiet.csv'
        "Title`nA" | Set-Content $source
        $directory = Join-Path $TestDrive 'quiet'
        # SilentlyContinue hides information records from the console, but
        # redirection still captures them. Ignore drops them: proof that every
        # message goes through the information stream and honours the preference.
        $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -InformationAction SilentlyContinue
        $output = @(Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Tasks' -ReportDirectory $directory -InformationAction Ignore 6>&1)
        @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }).Count | Should -Be 0
        @(Get-ChildItem $directory -Filter '*.report.json').Count | Should -Be 2
    }

    It 'uses no Write-Host in src/Reporting' {
        Import-Module PSScriptAnalyzer -RequiredVersion 1.25.0
        $findings = Invoke-ScriptAnalyzer -Path (Join-Path $RepoRoot 'src/Reporting') -IncludeRule 'PSAvoidUsingWriteHost' -Recurse
        @($findings).Count | Should -Be 0
    }
}

Describe 'Report documentation' {
    It 'has an example JSON report that validates against the schema' {
        $doc = Get-Content -Raw (Join-Path $RepoRoot 'docs/reports.md')
        $match = [regex]::Match($doc, '```json\r?\n(?<json>\{.*?\})\r?\n```', 'Singleline')
        $match.Success | Should -BeTrue
        Test-Json -Json $match.Groups['json'].Value -SchemaFile $schemaPath | Should -BeTrue
        $match.Groups['json'].Value | Should -BeLike '*contoso.sharepoint.com*'
    }
}
