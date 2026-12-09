BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'
}

Describe 'Import-SPListData parameters' {
    BeforeEach {
        Register-PnPMock
        Mock -ModuleName SPListImport Assert-ImportSource { 'xlsx' }
        Mock -ModuleName SPListImport Read-ImportSource { }
    }

    It 'does not allow -SiteUrl together with -Connection' {
        $connection = New-PnPMockConnection
        { Import-SPListData -Path 'projects.xlsx' -List 'Projects' -SiteUrl $siteUrl -Connection $connection } |
            Should -Throw -ErrorId 'AmbiguousParameterSet*'
    }

    It 'puts -SiteUrl and -Connection in different parameter sets' {
        $command = Get-Command Import-SPListData
        $command.Parameters['SiteUrl'].ParameterSets.Keys | Should -Be @('Url')
        $command.Parameters['Connection'].ParameterSets.Keys | Should -Be @('Connection')
    }

    It 'names the missing list and fails before the source is read' {
        { Import-SPListData -Path 'projects.xlsx' -SiteUrl $siteUrl } |
            Should -Throw -ErrorId 'SPListImport.MissingInput*' -ExpectedMessage '*target list*'
        Should -Invoke -ModuleName SPListImport Assert-ImportSource -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
    }

    It 'names the missing source path' {
        { Import-SPListData -List 'Projects' -SiteUrl $siteUrl } |
            Should -Throw -ErrorId 'SPListImport.MissingInput*' -ExpectedMessage '*source path*'
    }

    It 'names the missing site' {
        { Import-SPListData -Path 'projects.xlsx' -List 'Projects' } |
            Should -Throw -ErrorId 'SPListImport.MissingInput*' -ExpectedMessage '*target site*'
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
    }

    It 'accepts required inputs from a profile' {
        $profilePath = Join-Path $TestDrive 'profile.json'
        @{ schemaVersion = 1; siteUrl = $siteUrl; listName = 'Projects'; source = @{ path = 'projects.xlsx' } } |
            ConvertTo-Json | Set-Content $profilePath
        Mock -ModuleName SPListImport Connect-ImportTarget { throw 'stop here' }

        { Import-SPListData -ProfilePath $profilePath } | Should -Throw '*stop here*'
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 1 -Exactly
    }

    It 'uses an existing connection and does not open a new one' {
        Mock -ModuleName SPListImport Get-ImportTargetSchema { throw 'stop here' }
        $connection = New-PnPMockConnection -Url 'https://contoso.sharepoint.com/sites/Projects'

        { Import-SPListData -Path 'projects.xlsx' -List 'Projects' -Connection $connection } | Should -Throw '*stop here*'
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Get-ImportTargetSchema -Times 1 -Exactly -ParameterFilter {
            [object]::ReferenceEquals($Context.Connection, $connection)
        }
    }

    It 'has comment-based help for every parameter' {
        $help = Get-Help Import-SPListData -Full
        $documented = $help.parameters.parameter | Where-Object { $_.description } | ForEach-Object name
        $common = [System.Management.Automation.PSCmdlet]::CommonParameters + [System.Management.Automation.PSCmdlet]::OptionalCommonParameters
        $parameters = (Get-Command Import-SPListData).Parameters.Keys | Where-Object { $_ -notin $common }
        foreach ($name in $parameters) { $documented | Should -Contain $name -Because "-$name needs help text" }
        @($help.examples.example).Count | Should -BeGreaterOrEqual 2
    }
}
