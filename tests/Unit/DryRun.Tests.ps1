# Dry run (dry-run) through Import-SPListData with every PnP cmdlet mocked:
# all stages up to validation run, nothing is written, and the result equals
# that of an executing run. Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'
    $script:lookupListId = 'b6f3c1d2-4e5f-4a6b-8c7d-9e0f1a2b3c4d'
    $script:writeCmdlets = @('Add-PnPListItem', 'Set-PnPListItem', 'Remove-PnPListItem', 'New-PnPUser', 'Remove-PnPUser',
        'Add-PnPField', 'Set-PnPField', 'Remove-PnPField', 'New-PnPBatch', 'Invoke-PnPBatch', 'New-PnPTerm', 'Add-PnPGroupMember')

    function Invoke-Run {
        param([switch] $Execute)
        $arguments = @{
            Path = $script:source; SiteUrl = $siteUrl; List = 'Tasks'; Culture = 'de-DE'; DateFormats = @('dd.MM.yyyy')
            ReportDirectory = (Join-Path $TestDrive 'reports')
        }
        if ($Execute) { $arguments.Execute = $true; $arguments.Confirm = $false }
        $output = @(Import-SPListData @arguments 6>&1 3>$null)
        [pscustomobject]@{
            Result      = $output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' } | Select-Object -First 1
            Information = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { "$($_.MessageData)" })
            Context     = $script:LastContext
        }
    }

    function Get-InvalidSummary($Context) {
        @($Context.Records | Where-Object Status -EQ 'Invalid' | ForEach-Object {
                "$($_.Locator.Display): $((@($_.Issues | Where-Object Severity -EQ 'Error' | ForEach-Object Code) | Sort-Object) -join ',')"
            })
    }
}

Describe 'Dry run' {
    BeforeEach {
        $script:source = Join-Path $TestDrive 'tasks.csv'
        @(
            'Title,Owner,Project,Status,Amount,Due'
            'Kickoff,adele.vance@contoso.example.com,Alpha,open,"1.234,50",01.03.2024'
            'Review,megan.bowen@contoso.example.com,Beta,Closed,12,08.03.2024'
            'Retro,adele.vance@contoso.example.com,Alpha,Open,3,31.02.2024'
            'Planning,adele.vance@contoso.example.com,Gamma,Open,4,15.03.2024'
        ) | Set-Content -LiteralPath $source -Encoding utf8

        Register-PnPMock -ListTitle 'Tasks' -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Owner' -Type 'User' -SchemaXml '<Field Type="User" Name="Owner" UserSelectionMode="PeopleOnly" UserSelectionScope="0" />'
            New-PnPMockField -InternalName 'Project' -Type 'Lookup' -SchemaXml "<Field Type=`"Lookup`" Name=`"Project`" List=`"{$lookupListId}`" ShowField=`"Title`" />"
            New-PnPMockField -InternalName 'Status' -Type 'Choice' -SchemaXml '<Field Type="Choice" Name="Status"><CHOICES><CHOICE>Open</CHOICE><CHOICE>Closed</CHOICE></CHOICES></Field>'
            New-PnPMockField -InternalName 'Amount' -Type 'Number'
            New-PnPMockField -InternalName 'Due' -Type 'DateTime' -SchemaXml '<Field Type="DateTime" Name="Due" Format="DateOnly" />'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)

        # Read-only lookups of the resolvers.
        Mock -ModuleName SPListImport Get-PnPUser { [pscustomobject]@{ Id = 11; LoginName = 'i:0#.f|membership|adele.vance@contoso.example.com'; Email = 'adele.vance@contoso.example.com' } }
        Mock -ModuleName SPListImport Get-PnPGroup { @() }
        Mock -ModuleName SPListImport Invoke-PnPSPRestMethod {
            if ($Method -ne 'Post' -or $Url -notlike '*clientPeoplePickerResolveUser') { throw 'Invoke-PnPSPRestMethod may only call the people picker' }
            $key = "i:0#.f|membership|$($Content.queryParams.QueryString)"
            [pscustomobject]@{ value = (@{ IsResolved = $true; Key = $key } | ConvertTo-Json) }
        }
        # The lookup list and its key field; the target list and its schema otherwise.
        $script:targetList = Get-PnPMockState -Name List
        $script:schemaFields = Get-PnPMockState -Name Fields
        Mock -ModuleName SPListImport Get-PnPList {
            if ("$Identity" -eq $script:lookupListId) {
                [pscustomobject]@{ Id = [guid] $script:lookupListId; Title = 'Projects'; ItemCount = 2 }
            } else { $script:targetList }
        }
        # Pester does not bind Get-PnPField's parameters here; they arrive in $args.
        Mock -ModuleName SPListImport Get-PnPField {
            if (@($args) -contains '-Identity:') {
                [pscustomobject]@{ InternalName = 'Title'; TypeAsString = 'Text'; Indexed = $false }
            } else { $script:schemaFields }
        }
        Mock -ModuleName SPListImport Get-PnPListItem {
            [pscustomobject]@{ Id = 1; FieldValues = @{ ID = 1; Title = 'Alpha' } }
            [pscustomobject]@{ Id = 2; FieldValues = @{ ID = 2; Title = 'Beta' } }
        }

        # Every write cmdlet throws: a dry run must not call any of them.
        foreach ($command in $writeCmdlets) {
            Mock -ModuleName SPListImport $command ([scriptblock]::Create("throw 'Dry run called the write cmdlet $command.'"))
        }

        $script:LastContext = $null
        Mock -ModuleName SPListImport Write-ImportReport { $script:LastContext = $Context; Join-Path $TestDrive 'report.json' }
    }

    It 'runs every stage up to validation with person, lookup and choice fields, and writes nothing' {
        $run = Invoke-Run

        $run.Result.IsDryRun | Should -BeTrue
        $run.Result.Valid | Should -Be 2
        $run.Result.Invalid | Should -Be 2
        $run.Result.Created | Should -Be 0
        $run.Result.FailedRecordsPath | Should -BeNullOrEmpty
        foreach ($command in $writeCmdlets) { Should -Invoke -ModuleName SPListImport $command -Times 0 -Exactly }

        $records = $run.Context.Records
        @($records.Status) | Should -Be @('Valid', 'Valid', 'Invalid', 'Invalid')
        $records[0].Values['Owner'] | Should -Be 11
        $records[0].Values['Project'] | Should -Be 1
        $records[0].Values['Status'] | Should -Be 'Open'
        # A user not yet in the site is reported as it would be resolved, and not added.
        @($records[1].Issues.Code) | Should -Be 'user-will-be-added'
        $records[1].Values['Owner'].LoginName | Should -Be 'i:0#.f|membership|megan.bowen@contoso.example.com'
        @($records[2].Issues.Code) | Should -Be 'date-invalid'
        @($records[3].Issues.Code) | Should -Be 'lookup-not-found'
    }

    It 'outputs the counts, the mapping, the converted values and the issues with locators' {
        $run = Invoke-Run
        $output = $run.Context.Output

        $output.IsDryRun | Should -BeTrue
        $output.Counts.Total | Should -Be 4
        $output.Counts.Valid | Should -Be 2
        $output.Counts.Invalid | Should -Be 2
        ($output.Mapping | Where-Object SourceField -EQ 'Amount').TargetInternalName | Should -Be 'Amount'
        $output.Records[0].Values['Amount'] | Should -Be 1234.5
        $output.Records[2].Locator.Display | Should -Be 'tasks.csv, line 4'

        $run.Information | Should -Contain 'Dry run: 4 record(s) read: 2 valid, 2 invalid, 0 empty. Nothing was written.'
        $run.Information | Where-Object { $_ -like 'tasks.csv, line 4 `[Due`] Error date-invalid:*' } | Should -Not -BeNullOrEmpty
        $run.Information | Where-Object { $_ -like 'tasks.csv, line 5 `[Project`] Error lookup-not-found:*' } | Should -Not -BeNullOrEmpty
    }

    It 'predicts the executing run: the same records are invalid, with the same issues' {
        $dryRun = Invoke-Run
        $predicted = Get-InvalidSummary $dryRun.Context

        # Real import with mocked writes.
        $script:Queue = 0
        Mock -ModuleName SPListImport New-PnPUser { [pscustomobject]@{ Id = 21; LoginName = $LoginName } }
        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = 0
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem { $script:Queue++ }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            foreach ($n in 1..$script:Queue) { [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f (500 + $n)) } }
        }
        $executed = Invoke-Run -Execute

        $executed.Result.IsDryRun | Should -BeFalse
        $executed.Result.Created | Should -Be 2
        Get-InvalidSummary $executed.Context | Should -Be $predicted
        $predicted | Should -Be @('tasks.csv, line 4: date-invalid', 'tasks.csv, line 5: lookup-not-found')
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 2 -Exactly
        # The user not yet in the site was added once, before the write, and the item got the ID.
        Should -Invoke -ModuleName SPListImport New-PnPUser -Times 1 -Exactly
        $executed.Context.Records[1].Values['Owner'] | Should -Be 21
        @($executed.Context.Records.ItemId) | Should -Be @(501, 502, $null, $null)
    }
}
