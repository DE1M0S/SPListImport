# Import safety (add-import-safety-guarantees, add-upsert): writes limited to
# the write mode (insert by default; never delete), explicit and
# confirmed execution, validation first, no secrets, minimal personal data,
# duplicate awareness, out-of-scope targets refused. Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'
    $script:srcRoot = Join-Path $RepoRoot 'src'

    # PnP calls that change something, and where each allowed one may appear
    # (design D1, relative to src/). Everything else that changes SharePoint
    # is forbidden anywhere in src/.
    $script:AllowedWriteCalls = @{
        'Add-PnPListItem'        = @('SharePoint/WriteStage.ps1')    # new items
        'Set-PnPListItem'        = @('SharePoint/WriteStage.ps1')    # updates, writeMode update/upsert only
        'New-PnPBatch'           = @('SharePoint/WriteStage.ps1')
        'Invoke-PnPBatch'        = @('SharePoint/WriteStage.ps1')
        'New-PnPUser'            = @('Converters/UserResolver.ps1')  # D6: ensure user, real imports only
        'Invoke-PnPSPRestMethod' = @('Converters/UserResolver.ps1')  # people picker: resolves, changes nothing
    }

    function Find-ImportWriteCall {
        # Every call of a changing PnP cmdlet (verbs Set, Remove, New, Add,
        # Clear, Move, Invoke) that is not allowed at its place.
        param([Parameter(Mandatory)] [string] $Root)
        foreach ($file in Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.ps1', '*.psm1') {
            $relative = [System.IO.Path]::GetRelativePath($Root, $file.FullName).Replace('\', '/')
            $tokens = $null; $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref] $tokens, [ref] $errors)
            $calls = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
            foreach ($call in $calls) {
                $name = $call.GetCommandName()
                if (-not $name -or $name -notmatch '^(Set|Remove|New|Add|Clear|Move|Invoke)-PnP') { continue }
                $allowedIn = $AllowedWriteCalls[$name]
                if ($allowedIn -and $relative -in $allowedIn) { continue }
                "$($relative):$($call.Extent.StartLineNumber) $name"
            }
        }
    }

    # A command runtime whose ShouldProcess answers as configured and records
    # the question: lets a test decline the confirmation prompt.
    if (-not ('SPListImportTests.AnsweringRuntime' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Management.Automation;
using System.Management.Automation.Host;
namespace SPListImportTests {
    public class TestCmdlet : PSCmdlet { }
    public class AnsweringRuntime : ICommandRuntime {
        public bool Answer;
        public List<string> Questions = new List<string>();
        public PSHost Host { get { return null; } }
        public PSTransactionContext CurrentPSTransaction { get { return null; } }
        public bool ShouldContinue(string query, string caption) { return Answer; }
        public bool ShouldContinue(string query, string caption, ref bool yesToAll, ref bool noToAll) { return Answer; }
        public bool ShouldProcess(string target) { Questions.Add(target); return Answer; }
        public bool ShouldProcess(string target, string action) { Questions.Add(action + " | " + target); return Answer; }
        public bool ShouldProcess(string description, string warning, string caption) { Questions.Add(description); return Answer; }
        public bool ShouldProcess(string description, string warning, string caption, out ShouldProcessReason reason) {
            reason = ShouldProcessReason.None; Questions.Add(description); return Answer;
        }
        public void ThrowTerminatingError(ErrorRecord errorRecord) { throw errorRecord.Exception; }
        public bool TransactionAvailable() { return false; }
        public void WriteCommandDetail(string text) { }
        public void WriteDebug(string text) { }
        public void WriteError(ErrorRecord errorRecord) { }
        public void WriteObject(object sendToPipeline) { }
        public void WriteObject(object sendToPipeline, bool enumerateCollection) { }
        public void WriteProgress(ProgressRecord progressRecord) { }
        public void WriteProgress(long sourceId, ProgressRecord progressRecord) { }
        public void WriteVerbose(string text) { }
        public void WriteWarning(string text) { }
    }
}
'@
    }

    function Invoke-EngineWithAnswer {
        # Runs the engine as Import-SPListData -Execute would, with the prompt answered.
        param([hashtable] $Bound, [bool] $Answer)
        $runtime = [SPListImportTests.AnsweringRuntime]::new()
        $runtime.Answer = $Answer
        $cmdlet = [SPListImportTests.TestCmdlet]::new()
        $cmdlet.CommandRuntime = $runtime
        $result = & (Get-Module SPListImport) {
            param($B, $C)
            Invoke-ImportEngine -Options (Get-ImportOption -BoundParameters $B) -Cmdlet $C
        } $Bound $cmdlet 6>$null 3>$null
        [pscustomobject]@{ Result = $result; Questions = @($runtime.Questions) }
    }

    function New-ItemSource([int] $Count, [string] $Name = 'items.csv', [scriptblock] $Amount = { 1 }) {
        $path = Join-Path $TestDrive $Name
        @('Title,Amount') + @(1..$Count | ForEach-Object { "Item $_,$(& $Amount $_)" }) | Set-Content -LiteralPath $path
        $path
    }

    function Register-BatchMock {
        $script:Queue = 0
        $script:NextId = 0
        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = 0
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem { $script:Queue++ }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            foreach ($n in 1..$script:Queue) {
                $script:NextId++
                [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f $script:NextId) }
            }
        }
    }

    function Register-ListMock([int] $ItemCount = 0, [string] $BaseType = 'GenericList', [object[]] $ExtraField = @()) {
        Register-PnPMock -Field (@(
                New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
                New-PnPMockField -InternalName 'Amount' -Type 'Number' -SchemaXml '<Field Type="Number" Name="Amount" Max="100" />'
            ) + $ExtraField) -List ([pscustomobject]@{
                Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = $BaseType; ItemCount = $ItemCount
                EffectiveBasePermissions = New-PnPMockPermission
            }) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        Register-BatchMock
    }
}

Describe 'Writes limited to the write mode' {
    It 'finds no changing PnP call in src/ outside the allowed places' {
        @(Find-ImportWriteCall -Root $srcRoot) | Should -BeNullOrEmpty
    }

    It 'flags a call of Set-PnPListItem (or any other changing cmdlet) in a source file' {
        $copy = Join-Path $TestDrive 'src-copy'
        Copy-Item -LiteralPath $srcRoot -Destination $copy -Recurse
        @(
            'function Update-Something { Set-PnPListItem -List Tasks -Identity 1 -Values @{ Title = "x" } }'   # allowed in WriteStage.ps1 only
            'function Remove-Something { Remove-PnPListItem -List Tasks -Identity 1 -Force }'
            'function Add-Column { Add-PnPField -List Tasks -DisplayName X -InternalName X -Type Text }'
        ) | Set-Content -LiteralPath (Join-Path $copy 'Core/Sneaky.ps1')
        # An allowed cmdlet in the wrong place is flagged too.
        'function Write-Elsewhere { Add-PnPListItem -List Tasks -Values @{} }' | Set-Content -LiteralPath (Join-Path $copy 'Reporting/Sneaky.ps1')

        $findings = @(Find-ImportWriteCall -Root $copy)
        $findings | Should -Be @('Core/Sneaky.ps1:1 Set-PnPListItem', 'Core/Sneaky.ps1:2 Remove-PnPListItem', 'Core/Sneaky.ps1:3 Add-PnPField',
            'Reporting/Sneaky.ps1:1 Add-PnPListItem')
    }

    It 'calls no updating, deleting or schema-changing cmdlet in an executing insert run' {
        Register-ListMock
        $forbidden = 'Set-PnPListItem', 'Remove-PnPListItem', 'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'Set-PnPList',
            'New-PnPList', 'Remove-PnPList', 'Add-PnPContentTypeToList', 'Add-PnPView', 'Set-PnPView', 'Remove-PnPView'
        foreach ($command in $forbidden) { Mock -ModuleName SPListImport $command ([scriptblock]::Create("throw 'Called $command.'")) }

        $result = Import-SPListData -Path (New-ItemSource 3) -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 6>$null 3>$null
        $result.Created | Should -Be 3
        foreach ($command in $forbidden) { Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly }
    }

    It 'creates no item and deletes none in an executing update run' {
        Register-ListMock -ItemCount 3
        Mock -ModuleName SPListImport Get-PnPListItem {
            foreach ($n in 1..3) { [pscustomobject]@{ Id = 40 + $n; FieldValues = @{ ID = 40 + $n; Title = "Item $n"; Amount = [double] 1 } } }
        }
        $script:Updates = [System.Collections.Generic.List[object]]::new()
        Mock -ModuleName SPListImport Set-PnPListItem { $script:Queue++; $script:Updates.Add(@{ Id = $Identity.Id; Values = $Values }) }
        Mock -ModuleName SPListImport Remove-PnPListItem { throw 'Called Remove-PnPListItem.' }

        $source = New-ItemSource 3 -Amount { if ($args[0] -eq 2) { 5 } else { 1 } }
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -WriteMode update -KeyFields Title -Execute -Confirm:$false 6>$null 3>$null
        $result.Created | Should -Be 0
        $result.Updated | Should -Be 1
        $result.Unchanged | Should -Be 2
        $script:Updates.Count | Should -Be 1
        $script:Updates[0].Id | Should -Be 42
        @($script:Updates[0].Values.Keys) | Should -Be @('Amount')
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Remove-PnPListItem -Times 0 -Exactly
    }

    It 'does not create a field for a source column without a matching field' {
        Register-ListMock
        $source = Join-Path $TestDrive 'extra.csv'
        "Title,Budget Code`nKickoff,B-17" | Set-Content -LiteralPath $source
        $output = @(Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 3>&1 6>$null)
        ($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message) -join "`n" |
            Should -BeLike "*'Budget Code' matches no writable field and is not imported*"
        Should -Invoke -ModuleName SPListImport Add-PnPField -Times 0 -Exactly
        ($output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }).Created | Should -Be 1
    }
}

Describe 'Out-of-scope targets' {
    It 'stops at a document library before any record is converted, validated or written' {
        Register-ListMock -BaseType 'DocumentLibrary'
        Mock -ModuleName SPListImport ConvertTo-ImportValue { throw 'converted' }
        Mock -ModuleName SPListImport Test-ImportRecord { throw 'validated' }
        { Import-SPListData -Path (New-ItemSource 2) -SiteUrl $siteUrl -List 'Shared Documents' -Execute -Confirm:$false 6>$null 3>$null } |
            Should -Throw -ErrorId 'SPListImport.ListIsLibrary*' -ExpectedMessage '*Document libraries are not supported*'
        Should -Invoke -ModuleName SPListImport ConvertTo-ImportValue -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
    }

    It 'refuses a source column mapped to Attachments, saying attachments are not supported' {
        Register-ListMock -ExtraField @(New-PnPMockField -InternalName 'Attachments' -Type 'Attachments')
        $source = Join-Path $TestDrive 'attachments.csv'
        "Title,Files`nKickoff,report.pdf" | Set-Content -LiteralPath $source
        { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Mapping @{ Files = 'Attachments' } 6>$null 3>$null } |
            Should -Throw -ErrorId 'SPListImport.MappingInvalid*' -ExpectedMessage '*Attachments are not supported*'
    }

    It 'does not import a column named Attachments, saying attachments are not supported' {
        Register-ListMock -ExtraField @(New-PnPMockField -InternalName 'Attachments' -Type 'Attachments')
        $source = Join-Path $TestDrive 'attachments2.csv'
        "Title,Attachments`nKickoff,report.pdf" | Set-Content -LiteralPath $source
        $output = @(Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 3>&1 6>$null)
        ($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message) -join "`n" |
            Should -BeLike "*'Attachments' matches no writable field*Attachments are not supported.*"
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 1 -Exactly -ParameterFilter { -not $Values.ContainsKey('Attachments') }
    }
}

Describe 'Explicit and confirmed execution' {
    BeforeEach { Register-ListMock }

    Context 'upsert (item-update)' {
        BeforeEach {
            # Items 1 to 3 exist: item 1 unchanged, items 2 and 3 get a new amount, item 4 is new.
            Mock -ModuleName SPListImport Get-PnPListItem {
                foreach ($n in 1..3) { [pscustomobject]@{ Id = 40 + $n; FieldValues = @{ ID = 40 + $n; Title = "Item $n"; Amount = [double] 1 } } }
            }
            $script:upsertSource = New-ItemSource 4 -Name 'upsert.csv' -Amount { if ($args[0] -eq 1) { 1 } else { 7 } }
        }

        It 'names the write mode and the numbers to create and to update in the prompt' {
            $run = Invoke-EngineWithAnswer -Answer $false -Bound @{
                Path = $upsertSource; SiteUrl = $siteUrl; List = 'Projects'; Execute = $true; WriteMode = 'upsert'; KeyFields = @('Title')
            }
            $run.Questions | Should -Be @("Write mode upsert: create 1 list item(s) and update 2 (1 unchanged, not written) | list 'Projects' at $siteUrl")
            $run.Result.WriteMode | Should -Be 'upsert'
            $run.Result.Unchanged | Should -Be 1
            $run.Result.Valid | Should -Be 3
        }

        It 'reports an executing upsert: counts add up, the JSON validates, the records CSV names changed fields only' {
            Mock -ModuleName SPListImport Set-PnPListItem { $script:Queue++ }
            $reports = Join-Path $TestDrive 'upsert-reports'
            $result = Import-SPListData -Path $upsertSource -SiteUrl $siteUrl -List 'Projects' -WriteMode upsert -KeyFields Title `
                -ReportDirectory $reports -Execute -Confirm:$false 6>$null 3>$null
            $result.Created, $result.Updated, $result.Unchanged | Should -Be @(1, 2, 1)
            $json = Get-Content -LiteralPath $result.ReportPath -Raw
            Test-Json -Json $json -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
            $report = $json | ConvertFrom-Json
            $report.reportVersion | Should -Be 2
            $report.options.options.writeMode | Should -Be 'upsert'
            $c = $report.counts
            $c.read | Should -Be 4
            $c.empty + $c.invalid + $c.valid + $c.unchanged + $c.created + $c.updated + $c.failed + $c.unknown + $c.notProcessed | Should -Be 4
            $c.updated, $c.unchanged, $c.created | Should -Be @(2, 1, 1)
            $csv = Import-Csv -LiteralPath ($result.ReportFiles | Where-Object { $_ -like '*.records.csv' })
            @($csv | ForEach-Object { "$($_.Status)/$($_.ItemId)/$($_.ChangedFields)" }) | Should -Be @('Unchanged/41/', 'Updated/42/Amount', 'Updated/43/Amount', 'Created/3/')
            Get-Content -LiteralPath ($result.ReportFiles | Where-Object { $_ -like '*.records.csv' }) -Raw | Should -Not -BeLike '*,7,*'

            # Updates file: one row per changed field, old and new value, without the values opt-in.
            $result.UpdatesPath | Should -Be (Join-Path $reports "$($result.RunId).updates.csv")
            $updates = @(Import-Csv -LiteralPath $result.UpdatesPath)
            @($updates | ForEach-Object { "$($_.ItemId)/$($_.Field)/$($_.OldValue)/$($_.NewValue)" }) | Should -Be @('42/Amount/1/7', '43/Amount/1/7')
            @($updates[0].PSObject.Properties.Name) | Should -Be @('RunId', 'Locator', 'ItemId', 'Field', 'OldValue', 'NewValue')
            foreach ($file in $result.ReportFiles) { Get-Content -LiteralPath $file -Raw | Should -Not -Match '"(sourceValue|oldValue)"' }
        }

        It 'writes no updates file when nothing was updated' {
            Mock -ModuleName SPListImport Get-PnPListItem { }
            $result = Import-SPListData -Path $upsertSource -SiteUrl $siteUrl -List 'Projects' -WriteMode upsert -KeyFields Title `
                -ReportDirectory (Join-Path $TestDrive 'no-updates') -Execute -Confirm:$false 6>$null 3>$null
            $result.Created | Should -Be 4
            $result.UpdatesPath | Should -BeNullOrEmpty
            @(Get-ChildItem (Join-Path $TestDrive 'no-updates') -Filter '*.updates.csv').Count | Should -Be 0
        }

        It 'shows the same numbers in the dry-run summary, and the run output plans each record' {
            $output = @(Import-SPListData -Path $upsertSource -SiteUrl $siteUrl -List 'Projects' -WriteMode upsert -KeyFields Title 6>&1 3>$null)
            $summary = $output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] -and "$($_.MessageData)" -like 'Dry run*' }
            "$($summary.MessageData)" | Should -Be 'Dry run, write mode upsert: 4 record(s) read: 1 to create, 2 to update, 1 unchanged, 0 invalid, 0 empty. Nothing was written.'
            $report = Get-Content -LiteralPath ($output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }).ReportPath -Raw | ConvertFrom-Json
            @($report.records | ForEach-Object { "$($_.status)/$($_.action)/$($_.itemId)" }) | Should -Be @('Unchanged//41', 'Valid/Update/42', 'Valid/Update/43', 'Valid/Create/')
        }
    }

    It 'writes nothing when the user declines, and the result shows the run as not executed' {
        $run = Invoke-EngineWithAnswer -Bound @{ Path = (New-ItemSource 120); SiteUrl = $siteUrl; List = 'Projects'; Execute = $true } -Answer $false
        $run.Questions | Should -Be @("Create 120 list item(s) | list 'Projects' at $siteUrl")
        $run.Result.IsDryRun | Should -BeTrue
        $run.Result.Created | Should -Be 0
        $run.Result.Valid | Should -Be 120
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport New-PnPBatch -Times 0 -Exactly
    }

    It 'writes after the user confirms' {
        $run = Invoke-EngineWithAnswer -Bound @{ Path = (New-ItemSource 3); SiteUrl = $siteUrl; List = 'Projects'; Execute = $true } -Answer $true
        $run.Result.IsDryRun | Should -BeFalse
        $run.Result.Created | Should -Be 3
    }

    It 'writes without a prompt with -Execute -Confirm:$false' {
        $result = Import-SPListData -Path (New-ItemSource 3) -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 6>$null 3>$null
        $result.IsDryRun | Should -BeFalse
        $result.Created | Should -Be 3
    }

    It 'behaves like a dry run with -WhatIf, report included' {
        $directory = Join-Path $TestDrive "whatif-$([guid]::NewGuid().ToString('N'))"
        $result = Import-SPListData -Path (New-ItemSource 3) -SiteUrl $siteUrl -List 'Projects' -Execute -WhatIf -ReportDirectory $directory 6>$null 3>$null
        $result.IsDryRun | Should -BeTrue
        $result.Created | Should -Be 0
        $result.ReportPath | Should -Exist
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
    }

    It 'never asks without -Execute' {
        $run = Invoke-EngineWithAnswer -Bound @{ Path = (New-ItemSource 3); SiteUrl = $siteUrl; List = 'Projects' } -Answer $true
        $run.Questions | Should -BeNullOrEmpty
        $run.Result.IsDryRun | Should -BeTrue
    }
}

Describe 'Duplicate awareness' {
    It 'states the number of existing items in the prompt when duplicate detection is off' {
        Register-ListMock -ItemCount 5
        $run = Invoke-EngineWithAnswer -Bound @{ Path = (New-ItemSource 3); SiteUrl = $siteUrl; List = 'Projects'; Execute = $true } -Answer $false
        $run.Questions[0] | Should -BeLike 'Create 3 list item(s) (the list already has 5 item(s); duplicate detection is off*-DuplicateCheckFields)*'
    }

    It 'does not mention existing items when duplicate detection is on' {
        Register-ListMock -ItemCount 5
        $run = Invoke-EngineWithAnswer -Bound @{
            Path = (New-ItemSource 3); SiteUrl = $siteUrl; List = 'Projects'; Execute = $true; DuplicateCheckFields = @('Title')
        } -Answer $false
        $run.Questions | Should -Be @("Create 3 list item(s) | list 'Projects' at $siteUrl")
    }

    It 'does not mention existing items for an empty list' {
        Register-ListMock -ItemCount 0
        $run = Invoke-EngineWithAnswer -Bound @{ Path = (New-ItemSource 3); SiteUrl = $siteUrl; List = 'Projects'; Execute = $true } -Answer $false
        $run.Questions | Should -Be @("Create 3 list item(s) | list 'Projects' at $siteUrl")
    }
}

Describe 'Validation before writing' {
    It 'knows that the last of 1000 records is invalid before the first item is created, and writes the 999 others' {
        Register-ListMock
        $script:AtFirstWrite = $null
        Mock -ModuleName SPListImport Start-ImportJournal {
            $script:AtFirstWrite = @($Context.Records | ForEach-Object { $_.Status })
        }
        $source = New-ItemSource 1000 -Name 'thousand.csv' -Amount { param($n) if ($n -eq 1000) { 500 } else { 1 } }
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 6>$null 3>$null

        $script:AtFirstWrite.Count | Should -Be 1000
        $script:AtFirstWrite[999] | Should -Be 'Invalid'
        @($script:AtFirstWrite | Where-Object { $_ -eq 'Valid' }).Count | Should -Be 999
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 999 -Exactly
        $result.Created | Should -Be 999
        $result.Invalid | Should -Be 1
    }
}

Describe 'No secrets in profiles' {
    It 'rejects <Key> without echoing its value anywhere' -ForEach @(
        @{ Key = 'dryRun'; Json = '"dryRun": false'; Expected = '*cannot switch the dry run on or off*-Execute*'; Secret = $null }
        @{ Key = 'execute'; Json = '"options": { "execute": true }'; Expected = '*cannot switch the dry run on or off*-Execute*'; Secret = $null }
        @{ Key = 'clientSecret'; Json = '"clientSecret": "FICTIONAL-SECRET-9f3"'; Expected = '*/clientSecret*Secrets do not belong in a profile*'; Secret = 'FICTIONAL-SECRET-9f3' }
        @{ Key = 'privateKey (nested)'; Json = '"options": { "advanced": { "privateKey": "FICTIONAL-KEY-77a" } }'; Expected = '*/options/advanced/privateKey*'; Secret = 'FICTIONAL-KEY-77a' }
        @{ Key = 'connection.certificatePassword'; Json = '"connection": { "certificatePassword": "FICTIONAL-CERT-PW-5d2" }'; Expected = '*/connection/certificatePassword*-CertificatePassword*'; Secret = 'FICTIONAL-CERT-PW-5d2' }
        @{ Key = 'access_key'; Json = '"access_key": "FICTIONAL-ACCESS-31c"'; Expected = '*/access_key*'; Secret = 'FICTIONAL-ACCESS-31c' }
    ) {
        Register-ListMock
        $profilePath = Join-Path $TestDrive "profile-$([guid]::NewGuid().ToString('N')).json"
        "{ `"schemaVersion`": 1, `"listName`": `"Projects`", $Json }" | Set-Content -LiteralPath $profilePath
        $captured = & {
            try { Import-SPListData -ProfilePath $profilePath -Path (New-ItemSource 1) -SiteUrl $siteUrl -Verbose -InformationAction Continue }
            catch { $_; $_.FullyQualifiedErrorId; $_.Exception.ToString(); ($_.Exception.Data.Values | Out-String) }
        } *>&1 | Out-String -Width 500

        $captured | Should -BeLike $Expected
        $captured | Should -BeLike '*ProfileInvalid*'
        if ($Secret) {
            $captured | Should -Not -BeLike "*$Secret*"
            @(Get-ChildItem $TestDrive -Recurse -File | Where-Object { $_.FullName -ne $profilePath -and (Get-Content -Raw $_.FullName) -like "*$Secret*" }) | Should -BeNullOrEmpty
        }
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }
}

Describe 'Minimal personal data in logs and reports' {
    It 'names the locator, field and code of an unresolved user, and never shows source values' {
        Register-ListMock -ExtraField @(
            New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" UserSelectionMode="PeopleOnly" UserSelectionScope="0" />'
            New-PnPMockField -InternalName 'Notes' -Type 'Note'
        )
        Mock -ModuleName SPListImport Get-PnPUser { }
        Mock -ModuleName SPListImport Get-PnPGroup { @() }
        Mock -ModuleName SPListImport Invoke-PnPSPRestMethod { [pscustomobject]@{ value = '{"IsResolved":false,"MultipleMatches":[]}' } }
        $source = Join-Path $TestDrive 'people.csv'
        @(
            'Title,Amount,Owner,Notes'
            'ZEBRA-TITLE-91,7,nobody.known@contoso.example.com,PRIVATE-NOTE-44'
            'OTTER-TITLE-12,8,second.unknown@contoso.example.com,PRIVATE-NOTE-45'
        ) | Set-Content -LiteralPath $source
        $directory = Join-Path $TestDrive 'privacy-reports'

        $output = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $directory -XlsxReport `
            -Verbose -InformationAction Continue *>&1 | Out-String -Width 500

        $output | Should -BeLike "*people.csv, line 2 ``[Owner``] Error user-not-found:*"
        foreach ($value in 'ZEBRA-TITLE-91', 'OTTER-TITLE-12', 'nobody.known', 'second.unknown', 'PRIVATE-NOTE-44', 'PRIVATE-NOTE-45') {
            $output | Should -Not -BeLike "*$value*"
            foreach ($file in Get-ChildItem $directory -File -Exclude '*.xlsx') {
                Get-Content -Raw $file.FullName | Should -Not -BeLike "*$value*" -Because $file.Name
            }
        }
    }
}

Describe 'User registration side effect' {
    BeforeEach {
        Register-ListMock -ExtraField @(
            New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" UserSelectionMode="PeopleOnly" UserSelectionScope="0" />'
        )
        Mock -ModuleName SPListImport Get-PnPUser { }
        Mock -ModuleName SPListImport Get-PnPGroup { @() }
        Mock -ModuleName SPListImport Invoke-PnPSPRestMethod {
            [pscustomobject]@{ value = (@{ IsResolved = $true; Key = "i:0#.f|membership|$($Content.queryParams.QueryString)" } | ConvertTo-Json) }
        }
        Mock -ModuleName SPListImport New-PnPUser { [pscustomobject]@{ Id = 21; LoginName = $LoginName } }
        $script:source = Join-Path $TestDrive 'owners.csv'
        "Title,Owner`nKickoff,adele.vance@contoso.example.com" | Set-Content -LiteralPath $source
    }

    It 'lists the users added to the site in the report of a real import' {
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -Execute -Confirm:$false 6>$null 3>$null
        $result.Created | Should -Be 1
        $report = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
        @($report.usersAdded).Count | Should -Be 1
        $report.usersAdded[0].loginName | Should -Be 'i:0#.f|membership|adele.vance@contoso.example.com'
        $report.usersAdded[0].id | Should -Be 21
        $report.notes | Should -Contain "1 user(s) were added to the site's user list because person fields refer to them (see usersAdded)."
        Test-Json -Json (Get-Content -Raw $result.ReportPath) -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
    }

    It 'adds no user and reports none in a dry run' {
        $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' 6>$null 3>$null
        Should -Invoke -ModuleName SPListImport New-PnPUser -Times 0 -Exactly
        (Get-Content -Raw $result.ReportPath | ConvertFrom-Json).usersAdded | Should -BeNullOrEmpty
    }
}

Describe 'Safety documentation' {
    It 'is linked from README.md and its links resolve' {
        $readme = Get-Content -Raw (Join-Path $RepoRoot 'README.md')
        $readme | Should -BeLike '*(docs/safety.md)*'
        $doc = Get-Content -Raw (Join-Path $RepoRoot 'docs/safety.md')
        foreach ($match in [regex]::Matches($doc, '\]\((?<target>[^)#]+)(#[^)]*)?\)')) {
            $target = $match.Groups['target'].Value
            if ($target -match '^https?://') { continue }
            Join-Path $RepoRoot 'docs' $target | Should -Exist -Because "docs/safety.md links $target"
        }
    }
}
