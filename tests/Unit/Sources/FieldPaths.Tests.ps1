# Field paths in hierarchical sources, end to end (change add-nested-field-paths,
# tasks 4.1 and 4.2): a nested value from JSON and XML is mapped and converted
# like any other source field.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function Write-Source([string] $Name, [string] $Text) {
        $path = Join-Path $TestDrive $Name
        [System.IO.File]::WriteAllText($path, $Text, [System.Text.UTF8Encoding]::new($false))
        $path
    }

    function Invoke-DryRun {
        # Dry run with the values opt-in; returns the result, the mapping table
        # lines and each record's converted values as printed.
        param([Parameter(Mandatory)] [hashtable] $Arguments)
        $information = $null
        $verbose = Import-SPListData @Arguments -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports `
            -IncludeValuesInReport -InformationVariable information -Verbose 4>&1 3>$null 6>$null
        $result = @($verbose | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] })[0]
        [pscustomobject]@{
            Result  = $result
            Table   = @($information | Where-Object { 'FieldMapping' -in $_.Tags } | ForEach-Object { "$($_.MessageData)" })
            Values  = @($verbose | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like '*: Valid; *' } |
                    ForEach-Object { $_.Message -replace '^.*?: Valid; ', '' })
        }
    }
}

Describe 'Field paths in an import' {
    BeforeEach {
        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'OwnerMail' -Title 'Owner Mail' -Type 'Text'
            New-PnPMockField -InternalName 'Contact' -Type 'Text'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
        $script:jsonSource = Write-Source 'owners.json' (
            '[ { "Title": "Alpha", "owner": { "mail": "adele@contoso.example.com" } }, { "Title": "Beta", "owner": { "mail": "lee@contoso.example.com" } } ]')
        $script:xmlSource = Write-Source 'owners.xml' (
            '<projects><project><Title>Alpha</Title><owner><mail>adele@contoso.example.com</mail></owner></project>' +
            '<project><Title>Beta</Title><owner><mail>lee@contoso.example.com</mail></owner></project></projects>')
    }

    It 'matches owner.mail automatically to the field Owner Mail, with identical values from JSON and XML (task 4.1)' {
        $runs = foreach ($source in $jsonSource, $xmlSource) { Invoke-DryRun @{ Path = $source } }
        foreach ($run in $runs) {
            $run.Result.Valid | Should -Be 2
            $row = @($run.Table | Where-Object { $_ -match '^owner\.mail\s' })
            $row.Count | Should -Be 1
            $row[0] | Should -Match '^owner\.mail\s+Owner Mail\s+OwnerMail\s+Text\s+normalized name'
            $run.Values.Count | Should -Be 2
        }
        $runs[0].Values | Should -Be $runs[1].Values
        $runs[0].Values[0] | Should -BeLike '*OwnerMail = adele@contoso.example.com*'
    }

    It 'maps owner.mail manually with -Mapping, with identical values from JSON and XML (task 4.1)' {
        $runs = foreach ($source in $jsonSource, $xmlSource) {
            Invoke-DryRun @{ Path = $source; Mapping = @{ 'owner.mail' = 'Contact' } }
        }
        foreach ($run in $runs) {
            $run.Result.Valid | Should -Be 2
            @($run.Table | Where-Object { $_ -match '^owner\.mail\s+Contact\s+Contact\s+Text\s+parameter' }).Count | Should -Be 1
        }
        $runs[0].Values | Should -Be $runs[1].Values
        $runs[0].Values[1] | Should -BeLike '*Contact = lee@contoso.example.com*'
        $runs[0].Values[1] | Should -Not -BeLike '*OwnerMail*'
    }

    It 'applies a profile mapping with a path key (task 4.2)' {
        $profilePath = Join-Path $TestDrive 'owners.profile.json'
        [ordered]@{
            schemaVersion = 1
            siteUrl       = $siteUrl
            listName      = 'Projects'
            source        = [ordered]@{ path = $jsonSource }
            mapping       = [ordered]@{ 'owner.mail' = 'Contact' }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $profilePath
        InModuleScope SPListImport -Parameters @{ P = $profilePath } { @(Test-ImportProfile -Path $P) } | Should -BeNullOrEmpty
        $information = $null
        $verbose = Import-SPListData -ProfilePath $profilePath -ReportDirectory $reports -IncludeValuesInReport `
            -InformationVariable information -Verbose 4>&1 3>$null 6>$null
        @($information | Where-Object { 'FieldMapping' -in $_.Tags -and "$($_.MessageData)" -match '^owner\.mail\s+Contact\s+Contact\s+Text\s+profile' }).Count | Should -Be 1
        @($verbose | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like '*Contact = adele@contoso.example.com*' }).Count | Should -Be 1
    }
}
