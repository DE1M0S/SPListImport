# Reserved parameters fail until implemented (import-command; change
# reject-unimplemented-parameters).

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'
    $script:Reserved = & (Get-Module SPListImport) { $script:ReservedImportParameters }

    function Get-AssertError([hashtable] $Bound) {
        try {
            & (Get-Module SPListImport) { param($B) Assert-ImportParameterImplemented -BoundParameters $B } $Bound
            $null
        } catch {
            $_
        }
    }

    function New-Source {
        $path = Join-Path $TestDrive 'items.csv'
        "Title`nKickoff" | Set-Content -LiteralPath $path
        $path
    }
}

Describe 'Assert-ImportParameterImplemented' {
    It 'lists exactly the parameters of the planned features' {
        @($script:Reserved.Keys) | Should -Be @('InteractiveMapping', 'Preview', 'SaveProfile', 'ResumeFrom', 'IncludeUnknown')
    }

    It 'rejects -<Name> on its own, naming it and its feature' -ForEach @(
        @{ Name = 'InteractiveMapping'; Value = [switch] $true; Feature = 'mapping assistance' }
        @{ Name = 'Preview'; Value = [switch] $true; Feature = 'mapping assistance' }
        @{ Name = 'SaveProfile'; Value = './profiles/new.json'; Feature = 'mapping assistance' }
        @{ Name = 'ResumeFrom'; Value = './reports/20261209T143012Z-7f3a.report.json'; Feature = 'import resume' }
        @{ Name = 'IncludeUnknown'; Value = [switch] $true; Feature = 'import resume' }
    ) {
        $err = Get-AssertError @{ $Name = $Value }
        $err | Should -Not -BeNullOrEmpty
        $err.FullyQualifiedErrorId | Should -Be 'SPListImport.ParameterNotImplemented'
        $err.Exception.Message | Should -BeLike "*-$Name ($Feature)*not implemented yet*"
    }

    It 'never puts the parameter value into the message' {
        $err = Get-AssertError @{ ResumeFrom = '/home/adele/reports/secret-run.report.json' }
        $err.Exception.Message | Should -Not -BeLike '*adele*'
        $err.Exception.Message | Should -Not -BeLike '*secret-run*'
    }

    It 'names every requested parameter in one error' {
        $err = Get-AssertError @{ Preview = [switch] $true; ResumeFrom = 'r.json' }
        $err.Exception.Message | Should -BeLike '*-Preview (mapping assistance), -ResumeFrom (import resume)*'
    }

    It 'treats an empty -ResumeFrom as a request' {
        (Get-AssertError @{ ResumeFrom = '' }).FullyQualifiedErrorId | Should -Be 'SPListImport.ParameterNotImplemented'
    }

    It 'accepts a reserved switch set to $false' {
        Get-AssertError @{ Preview = [switch] $false; IncludeUnknown = [switch] $false } | Should -BeNullOrEmpty
    }

    It 'accepts a run without reserved parameters' {
        Get-AssertError @{ Path = 'items.csv'; Execute = [switch] $true } | Should -BeNullOrEmpty
    }
}

Describe 'Import-SPListData with a reserved parameter' {
    BeforeEach {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text' -Required) -List ([pscustomobject]@{
                Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = 'GenericList'; ItemCount = 0
                EffectiveBasePermissions = New-PnPMockPermission
            }) -CurrentConnection (New-PnPMockConnection -Url $script:siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        Mock -ModuleName SPListImport Read-ImportProfile { throw 'profile read' }
        Mock -ModuleName SPListImport Read-ImportSource { throw 'source read' }
        $script:reportDirectory = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
    }

    It 'stops -ResumeFrom with -Execute before reading, connecting or writing' {
        $source = New-Source
        { Import-SPListData -Path $source -SiteUrl $script:siteUrl -List 'Projects' -Execute -Confirm:$false `
                -ResumeFrom './reports/20261209T143012Z-7f3a.report.json' -ReportDirectory $script:reportDirectory } |
            Should -Throw -ErrorId 'SPListImport.ParameterNotImplemented,*' -ExpectedMessage '*-ResumeFrom*'
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Get-PnPList -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        Test-Path -LiteralPath $script:reportDirectory | Should -BeFalse
    }

    It 'stops -Preview before the profile is read' {
        { Import-SPListData -ProfilePath (Join-Path $TestDrive 'weekly.json') -Preview -ReportDirectory $script:reportDirectory } |
            Should -Throw -ErrorId 'SPListImport.ParameterNotImplemented,*' -ExpectedMessage '*-Preview*'
        Should -Invoke -ModuleName SPListImport Read-ImportProfile -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
        Test-Path -LiteralPath $script:reportDirectory | Should -BeFalse
    }

}

Describe 'Import-SPListData with a reserved switch set to $false' {
    It 'runs a dry run with -Preview:$false as if the switch were absent' {
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text' -Required) -List ([pscustomobject]@{
                Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = 'GenericList'; ItemCount = 0
                EffectiveBasePermissions = New-PnPMockPermission
            }) -CurrentConnection (New-PnPMockConnection -Url $script:siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $result = Import-SPListData -Path (New-Source) -SiteUrl $script:siteUrl -List 'Projects' -Preview:$false 6>$null
        $result.IsDryRun | Should -BeTrue
        $result.Valid | Should -Be 1
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
    }
}

Describe 'Help of the reserved parameters' {
    It 'marks exactly the reserved parameters as not implemented' {
        $marker = 'Not implemented yet: using it stops the run.'
        $parameters = (Get-Command Import-SPListData).Parameters.Keys |
            Where-Object { $_ -notin [System.Management.Automation.PSCmdlet]::CommonParameters -and
                $_ -notin [System.Management.Automation.PSCmdlet]::OptionalCommonParameters }
        $marked = foreach ($name in $parameters) {
            $text = (Get-Help Import-SPListData -Parameter $name).description.Text -join ' '
            if ($text -like "*$marker*") { $name }
        }
        @($marked | Sort-Object) | Should -Be @($script:Reserved.Keys | Sort-Object)
    }
}
