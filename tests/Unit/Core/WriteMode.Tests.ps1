BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'
}

Describe 'Write mode options and parameters (item-update)' {
    BeforeEach {
        Register-PnPMock
        Mock -ModuleName SPListImport Assert-ImportSource { 'xlsx' }
        Mock -ModuleName SPListImport Read-ImportSource { }
    }

    It 'lets -WriteMode and -KeyFields override the profile' {
        $options = InModuleScope SPListImport {
            $importProfile = [ordered]@{ options = [ordered]@{ writeMode = 'upsert'; keyFields = @('Code') } }
            Get-ImportOption -ImportProfile $importProfile -BoundParameters @{ WriteMode = 'update'; KeyFields = @('Code', 'Year') }
        }
        $options.options.writeMode | Should -Be 'update'
        @($options.options.keyFields) | Should -Be @('Code', 'Year')
    }

    It 'takes the write mode from the profile when the command line sets none' {
        $options = InModuleScope SPListImport {
            $importProfile = [ordered]@{ options = [ordered]@{ writeMode = 'upsert'; keyFields = @('Code') } }
            Get-ImportOption -ImportProfile $importProfile -BoundParameters @{}
        }
        $options.options.writeMode | Should -Be 'upsert'
    }

    It 'rejects -WriteMode merge before the source is read' {
        { Import-SPListData -Path 'projects.xlsx' -List 'Projects' -SiteUrl $siteUrl -WriteMode merge } |
            Should -Throw -ErrorId 'ParameterArgumentValidationError*' -ExpectedMessage '*insert,update,upsert*'
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
    }

    It 'stops <Mode> without key fields before any SharePoint call' -ForEach @(@{ Mode = 'update' }, @{ Mode = 'upsert' }) {
        { Import-SPListData -Path 'projects.xlsx' -List 'Projects' -SiteUrl $siteUrl -WriteMode $Mode } |
            Should -Throw -ErrorId 'SPListImport.KeyFieldsMissing*' -ExpectedMessage "*'$Mode' needs key fields*"
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
    }

    It 'warns that key fields are ignored in an insert run' {
        $warnings = InModuleScope SPListImport {
            $options = Get-ImportOption -BoundParameters @{ KeyFields = @('Code') }
            Assert-ImportWriteMode -Options $options 3>&1
        }
        "$warnings" | Should -BeLike '*keyFields is ignored*insert*'
    }

    It 'gives no warning without key fields in an insert run' {
        $warnings = InModuleScope SPListImport { Assert-ImportWriteMode -Options (Get-ImportOption -BoundParameters @{}) 3>&1 }
        $warnings | Should -BeNullOrEmpty
    }

    It 'documents -WriteMode and -KeyFields in the help' {
        $help = Get-Help Import-SPListData -Full
        $names = $help.parameters.parameter | Where-Object { $_.description } | ForEach-Object name
        $names | Should -Contain 'WriteMode'
        $names | Should -Contain 'KeyFields'
    }
}
