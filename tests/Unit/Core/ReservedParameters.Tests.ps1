# Reserved parameters fail until implemented (import-command; change
# reject-unimplemented-parameters). Every parameter it reserved is implemented
# now (add-import-resume, add-mapping-assistance), so the table is empty. The
# mechanism stays for the next planned feature; these tests put an entry into
# the table for their duration and restore it afterwards.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/pmo'

    function Set-ReservedTable([System.Collections.IDictionary] $Table) {
        & (Get-Module SPListImport) { param($T) $script:ReservedImportParameters = $T } $Table
    }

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

Describe 'Reserved parameters today' {
    It 'reserves no parameter: every planned one is implemented' {
        @(& (Get-Module SPListImport) { $script:ReservedImportParameters.Keys }) | Should -BeNullOrEmpty
    }

    It 'marks no parameter as not implemented in the help' {
        $marker = 'Not implemented yet'
        $parameters = (Get-Command Import-SPListData).Parameters.Keys |
            Where-Object { $_ -notin [System.Management.Automation.PSCmdlet]::CommonParameters -and
                $_ -notin [System.Management.Automation.PSCmdlet]::OptionalCommonParameters }
        $marked = foreach ($name in $parameters) {
            $text = (Get-Help Import-SPListData -Parameter $name).description.Text -join ' '
            if ($text -like "*$marker*") { $name }
        }
        @($marked) | Should -BeNullOrEmpty
    }
}

Describe 'Assert-ImportParameterImplemented with a reserved parameter' {
    BeforeEach {
        $script:saved = & (Get-Module SPListImport) { $script:ReservedImportParameters }
        Set-ReservedTable ([ordered]@{ Preview = 'test feature'; SaveProfile = 'test feature' })
    }
    AfterEach { Set-ReservedTable $script:saved }

    It 'rejects -<Name>, naming it and its feature' -ForEach @(
        @{ Name = 'Preview'; Value = [switch] $true }
        @{ Name = 'SaveProfile'; Value = './profiles/new.json' }
    ) {
        $err = Get-AssertError @{ $Name = $Value }
        $err | Should -Not -BeNullOrEmpty
        $err.FullyQualifiedErrorId | Should -Be 'SPListImport.ParameterNotImplemented'
        $err.Exception.Message | Should -BeLike "*-$Name (test feature)*not implemented yet*"
    }

    It 'never puts the parameter value into the message' {
        $err = Get-AssertError @{ SaveProfile = '/home/adele/profiles/secret-run.json' }
        $err.Exception.Message | Should -Not -BeLike '*adele*'
        $err.Exception.Message | Should -Not -BeLike '*secret-run*'
    }

    It 'names every requested parameter in one error' {
        $err = Get-AssertError @{ Preview = [switch] $true; SaveProfile = 'p.json' }
        $err.Exception.Message | Should -BeLike '*-Preview (test feature), -SaveProfile (test feature)*'
    }

    It 'treats an empty value as a request' {
        (Get-AssertError @{ SaveProfile = '' }).FullyQualifiedErrorId | Should -Be 'SPListImport.ParameterNotImplemented'
    }

    It 'accepts a reserved switch set to $false' {
        Get-AssertError @{ Preview = [switch] $false } | Should -BeNullOrEmpty
    }

    It 'accepts a run without reserved parameters' {
        Get-AssertError @{ Path = 'items.csv'; Execute = [switch] $true } | Should -BeNullOrEmpty
    }
}

Describe 'Import-SPListData with a reserved parameter' {
    BeforeEach {
        $script:saved = & (Get-Module SPListImport) { $script:ReservedImportParameters }
        Set-ReservedTable ([ordered]@{ Preview = 'test feature'; SaveProfile = 'test feature' })
        Register-PnPMock -Field @(New-PnPMockField -InternalName 'Title' -Type 'Text' -Required) -List ([pscustomobject]@{
                Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = 'GenericList'; ItemCount = 0
                EffectiveBasePermissions = New-PnPMockPermission
            }) -CurrentConnection (New-PnPMockConnection -Url $script:siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:reportDirectory = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
    }
    AfterEach { Set-ReservedTable $script:saved }

    It 'stops before reading, connecting or writing' {
        Mock -ModuleName SPListImport Read-ImportSource { throw 'source read' }
        { Import-SPListData -Path (New-Source) -SiteUrl $script:siteUrl -List 'Projects' -Execute -Confirm:$false `
                -SaveProfile './profiles/new.json' -ReportDirectory $script:reportDirectory } |
            Should -Throw -ErrorId 'SPListImport.ParameterNotImplemented,*' -ExpectedMessage '*-SaveProfile*'
        Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Get-PnPList -Times 0 -Exactly
        Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly
        Test-Path -LiteralPath $script:reportDirectory | Should -BeFalse
    }

    It 'stops before the profile is read' {
        Mock -ModuleName SPListImport Read-ImportProfile { throw 'profile read' }
        { Import-SPListData -ProfilePath (Join-Path $TestDrive 'weekly.json') -Preview -ReportDirectory $script:reportDirectory } |
            Should -Throw -ErrorId 'SPListImport.ParameterNotImplemented,*' -ExpectedMessage '*-Preview*'
        Should -Invoke -ModuleName SPListImport Read-ImportProfile -Times 0 -Exactly
    }

    It 'runs a dry run with the reserved switch set to $false as if it were absent' {
        $result = Import-SPListData -Path (New-Source) -SiteUrl $script:siteUrl -List 'Projects' -Preview:$false `
            -ReportDirectory $script:reportDirectory 6>$null
        $result.IsDryRun | Should -BeTrue
        $result.Valid | Should -Be 1
    }
}
