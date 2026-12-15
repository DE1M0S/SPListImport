# Unit tests for the detailed result (import-command "Detailed result on
# request", add-import-result-details) through Import-SPListData with every
# PnP cmdlet mocked. Fictional data only.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'
    $script:detailProperties = @('Mapping', 'MappingIssues', 'TargetFields', 'Records')

    function Invoke-Run {
        param([switch] $Details, [switch] $Execute, [hashtable] $Extra = @{})
        $arguments = @{
            Path = $script:source; SiteUrl = $siteUrl; List = 'Projects'; Culture = 'de-DE'
            ReportDirectory = $script:reports
        } + $Extra
        if ($Details) { $arguments.IncludeDetails = $true }
        if ($Execute) { $arguments.Execute = $true; $arguments.Confirm = $false }
        @(Import-SPListData @arguments 6>$null 3>$null) |
            Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' } | Select-Object -First 1
    }
}

Describe 'Detailed result (-IncludeDetails)' {
    BeforeEach {
        $script:source = Join-Path $TestDrive 'projects.csv'
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid().ToString('N'))"
        @(
            'Title,Budget,Code,Status,Notes'
            'Alpha,"4711,25",P-1,Open,first'
            'Beta,12,P-3,Done,second'
            'Gamma,abc,P-4,Open,third'
        ) | Set-Content -LiteralPath $source -Encoding utf8

        Register-PnPMock -ListTitle 'Projects' -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Budget' -Type 'Number'
            New-PnPMockField -InternalName 'Code' -Type 'Text' -Indexed
            New-PnPMockField -InternalName 'Status' -Type 'Choice' -SchemaXml '<Field Type="Choice" Name="Status"><CHOICES><CHOICE>Open</CHOICE><CHOICE>Done</CHOICE></CHOICES></Field>'
            New-PnPMockField -InternalName 'Remarks' -Type 'Note'
            New-PnPMockField -InternalName 'Archived' -Type 'Text' -ReadOnly
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)

        # Existing item 57 has the code P-3 (used by the upsert test).
        Mock -ModuleName SPListImport Get-PnPListItem {
            $item = [pscustomobject]@{ Id = 57; FieldValues = @{ ID = 57; Title = 'Beta'; Budget = 12.0; Code = 'P-3'; Status = 'Open' } }
            if (-not $Query -or $Query -like '*>P-3<*') { $item }
        }

        $script:Queue = 0
        Mock -ModuleName SPListImport New-PnPBatch {
            $script:Queue = 0
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        Mock -ModuleName SPListImport Add-PnPListItem { $script:Queue++ }
        Mock -ModuleName SPListImport Invoke-PnPBatch {
            foreach ($n in 1..$script:Queue) { [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f (500 + $n)) } }
        }
    }

    It 'adds none of the detail properties without the switch' {
        $result = Invoke-Run
        $result.Total | Should -Be 3
        foreach ($name in $detailProperties) { $result.PSObject.Properties[$name] | Should -BeNullOrEmpty }
    }

    It 'lists every source field, the unmapped one without a target, and the unfed writable target' {
        $result = Invoke-Run -Details
        foreach ($name in $detailProperties) { $result.PSObject.Properties[$name] | Should -Not -BeNullOrEmpty }

        $budget = $result.Mapping | Where-Object SourceField -EQ 'Budget'
        $budget.TargetInternalName | Should -Be 'Budget'
        $budget.TargetType | Should -Be 'Number'
        $budget.Origin | Should -Not -BeNullOrEmpty
        $notes = $result.Mapping | Where-Object SourceField -EQ 'Notes'
        $notes | Should -Not -BeNullOrEmpty
        $notes.TargetInternalName | Should -BeNullOrEmpty
        $remarks = $result.Mapping | Where-Object TargetInternalName -EQ 'Remarks'
        $remarks.SourceField | Should -BeNullOrEmpty
    }

    It 'lists only the writable target fields' {
        $result = Invoke-Run -Details
        @($result.TargetFields.InternalName) | Should -Contain 'Title'
        @($result.TargetFields.InternalName) | Should -Contain 'Remarks'
        @($result.TargetFields.InternalName) | Should -Not -Contain 'Archived'
        ($result.TargetFields | Where-Object InternalName -EQ 'Title').Required | Should -BeTrue
        ($result.TargetFields | Where-Object InternalName -EQ 'Budget').Type | Should -Be 'Number'
    }

    It 'gives an invalid record its issues and converted values, in source order' {
        $result = Invoke-Run -Details
        @($result.Records.Status) | Should -Be @('Valid', 'Valid', 'Invalid')
        $result.Records[0].Values['Budget'] | Should -Be 4711.25
        $invalid = $result.Records[2]
        $invalid.Locator.Display | Should -Be 'projects.csv, line 4'
        @($invalid.Issues | Where-Object Severity -EQ 'Error').Field | Should -Be 'Budget'
        $invalid.Values['Title'] | Should -Be 'Gamma'
    }

    It 'gives a planned update its action, item ID and changed fields' {
        $result = Invoke-Run -Details -Extra @{ WriteMode = 'upsert'; KeyFields = @('Code') }
        $update = $result.Records[1]
        $update.Locator.Display | Should -Be 'projects.csv, line 3'
        $update.Status | Should -Be 'Valid'
        $update.Action | Should -Be 'Update'
        $update.ItemId | Should -Be 57
        @($update.ChangedFields) | Should -Be @('Status')
        $result.Records[0].Action | Should -Be 'Create'
    }

    It 'gives the records of a real import their item IDs' {
        $result = Invoke-Run -Details -Execute
        $result.IsDryRun | Should -BeFalse
        @($result.Records.Status) | Should -Be @('Created', 'Created', 'Invalid')
        @($result.Records.ItemId) | Should -Be @(501, 502, $null)
    }

    It 'keeps the converted values out of the report without -IncludeValuesInReport' {
        $result = Invoke-Run -Details
        $result.Records[0].Values['Budget'] | Should -Be 4711.25
        foreach ($file in $result.ReportFiles) {
            $text = Get-Content -LiteralPath $file -Raw
            $text | Should -Not -BeLike '*4711*'
            $text | Should -Not -BeLike '*Alpha*'
        }
    }
}
