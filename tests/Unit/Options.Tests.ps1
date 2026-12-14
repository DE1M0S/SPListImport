BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers/Initialize-TestEnvironment.ps1')
}

Describe 'Options precedence (defaults <- profile <- bound parameters)' {
    It 'lets a bound parameter override the profile' {
        InModuleScope SPListImport {
            $importProfile = @{ source = @{ worksheet = 'Import' } }
            $options = Get-ImportOption -BoundParameters @{ Worksheet = 'Data' } -ImportProfile $importProfile
            $options.source.worksheet | Should -Be 'Data'
        }
    }

    It 'uses the profile value when no parameter is bound' {
        InModuleScope SPListImport {
            $options = Get-ImportOption -BoundParameters @{} -ImportProfile @{ source = @{ worksheet = 'Import' } }
            $options.source.worksheet | Should -Be 'Import'
        }
    }

    It 'uses the built-in defaults when neither sets a value' {
        InModuleScope SPListImport {
            $options = Get-ImportOption -BoundParameters @{}
            $options.options.batchSize | Should -Be 100
            $options.options.continueOnError | Should -BeTrue
            $options.options.culture | Should -Be 'invariant'
            $options.options.multiValueDelimiter | Should -Be ';'
            $options.run.execute | Should -BeFalse
            $options.run.reportDirectory | Should -Be './reports'
            $options.run.xlsxReport | Should -BeFalse
        }
    }

    It 'takes the suggestion threshold from the profile, the parameter over the profile, and 75 by default' {
        InModuleScope SPListImport {
            $importProfile = @{ options = @{ suggestionThreshold = 85 } }
            (Get-ImportOption -BoundParameters @{}).options.suggestionThreshold | Should -Be 75
            (Get-ImportOption -BoundParameters @{} -ImportProfile $importProfile).options.suggestionThreshold | Should -Be 85
            (Get-ImportOption -BoundParameters @{ SuggestionThreshold = 60 } -ImportProfile $importProfile).options.suggestionThreshold | Should -Be 60
        }
    }

    It 'takes resolveUserDisplayNames from the profile, lets -ResolveUserDisplayNames:$false override it, and is off by default' {
        InModuleScope SPListImport {
            $importProfile = @{ options = @{ resolveUserDisplayNames = $true } }
            (Get-ImportOption -BoundParameters @{}).options.resolveUserDisplayNames | Should -BeFalse
            (Get-ImportOption -BoundParameters @{} -ImportProfile $importProfile).options.resolveUserDisplayNames | Should -BeTrue
            $off = [System.Management.Automation.SwitchParameter]::new($false)
            (Get-ImportOption -BoundParameters @{ ResolveUserDisplayNames = $off } -ImportProfile $importProfile).options.resolveUserDisplayNames | Should -BeFalse
            $on = [System.Management.Automation.SwitchParameter]::new($true)
            (Get-ImportOption -BoundParameters @{ ResolveUserDisplayNames = $on }).options.resolveUserDisplayNames | Should -BeTrue
        }
    }

    It 'takes sharePointExportValues from the profile, lets -SharePointExportValues:$false override it, and is off by default' {
        InModuleScope SPListImport {
            $importProfile = @{ options = @{ sharePointExportValues = $true } }
            (Get-ImportOption -BoundParameters @{}).options.sharePointExportValues | Should -BeFalse
            (Get-ImportOption -BoundParameters @{} -ImportProfile $importProfile).options.sharePointExportValues | Should -BeTrue
            $off = [System.Management.Automation.SwitchParameter]::new($false)
            (Get-ImportOption -BoundParameters @{ SharePointExportValues = $off } -ImportProfile $importProfile).options.sharePointExportValues | Should -BeFalse
            $on = [System.Management.Automation.SwitchParameter]::new($true)
            (Get-ImportOption -BoundParameters @{ SharePointExportValues = $on }).options.sharePointExportValues | Should -BeTrue
        }
    }

    It 'takes the report retention from the profile, the parameter over the profile, and none by default' {
        InModuleScope SPListImport {
            $importProfile = @{ options = @{ reportRetentionDays = 90; reportRetentionRuns = 10 } }
            $default = Get-ImportOption -BoundParameters @{}
            $default.options.reportRetentionDays | Should -BeNullOrEmpty
            $default.options.reportRetentionRuns | Should -BeNullOrEmpty
            $merged = Get-ImportOption -BoundParameters @{ ReportRetentionDays = 30 } -ImportProfile $importProfile
            $merged.options.reportRetentionDays | Should -Be 30
            $merged.options.reportRetentionRuns | Should -Be 10
        }
    }

    It 'lets an explicit $false parameter override a profile $true' {
        InModuleScope SPListImport {
            $importProfile = @{ options = @{ continueOnError = $true } }
            $options = Get-ImportOption -BoundParameters @{ ContinueOnError = $false } -ImportProfile $importProfile
            $options.options.continueOnError | Should -BeFalse
        }
    }

    It 'merges the mapping key by key' {
        InModuleScope SPListImport {
            $importProfile = @{ mapping = @{ 'Project name' = 'Title'; 'Owner' = 'ProjectOwner'; 'Notes' = 'Comments' } }
            $bound = @{ Mapping = @{ 'Owner' = 'Manager'; 'Notes' = $null; 'Budget' = 'Budget0' } }
            $options = Get-ImportOption -BoundParameters $bound -ImportProfile $importProfile

            $options.mapping['Project name'] | Should -Be 'Title'
            $options.mapping['Owner'] | Should -Be 'Manager'
            $options.mapping.ContainsKey('Notes') | Should -BeTrue
            $options.mapping['Notes'] | Should -BeNullOrEmpty
            $options.mapping['Budget'] | Should -Be 'Budget0'
        }
    }

    It 'converts switch parameters to booleans' {
        InModuleScope SPListImport {
            $options = Get-ImportOption -BoundParameters @{ Execute = [switch]$true }
            $options.run.execute | Should -BeOfType ([bool])
            $options.run.execute | Should -BeTrue
        }
    }

    It 'never reads run settings, a connection object or a password from a profile' {
        InModuleScope SPListImport {
            $importProfile = @{
                execute    = $true
                run        = @{ execute = $true }
                connection = @{ connection = 'from-profile'; certificatePassword = 'FICTIONAL-SECRET' }
                options    = @{ dryRun = $false; execute = $true }
            }
            $options = Get-ImportOption -BoundParameters @{} -ImportProfile $importProfile
            $options.run.execute | Should -BeFalse
            $options.connection.connection | Should -BeNullOrEmpty
            $options.connection.certificatePassword | Should -BeNullOrEmpty
        }
    }

    It 'returns a read-only options object' {
        InModuleScope SPListImport {
            $options = Get-ImportOption -BoundParameters @{ Worksheet = 'Data' }
            { $options.source['worksheet'] = 'Other' } | Should -Throw
            { $options['listName'] = 'Other' } | Should -Throw
        }
    }
}

Describe 'Sign-in settings from a profile (add-profile-connection-settings)' {
    BeforeAll {
        $script:ProfileSignIn = @{
            schemaVersion = 2
            connection    = @{
                clientId              = '00000000-0000-0000-0000-000000000001'
                tenant                = 'contoso.onmicrosoft.com'
                certificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
            }
        }
    }

    It 'takes clientId, tenant and the sign-in method from the profile' {
        $options = InModuleScope SPListImport -Parameters @{ P = $ProfileSignIn } { Get-ImportOption -BoundParameters @{} -ImportProfile $P }
        $options.connection.clientId | Should -Be '00000000-0000-0000-0000-000000000001'
        $options.connection.tenant | Should -Be 'contoso.onmicrosoft.com'
        $options.connection.certificateThumbprint | Should -Be '0123456789ABCDEF0123456789ABCDEF01234567'
    }

    It 'lets -ClientId and -Tenant each override the profile value' {
        $options = InModuleScope SPListImport -Parameters @{ P = $ProfileSignIn } {
            Get-ImportOption -BoundParameters @{ ClientId = '00000000-0000-0000-0000-000000000002' } -ImportProfile $P
        }
        $options.connection.clientId | Should -Be '00000000-0000-0000-0000-000000000002'
        $options.connection.tenant | Should -Be 'contoso.onmicrosoft.com'
        $options.connection.certificateThumbprint | Should -Be '0123456789ABCDEF0123456789ABCDEF01234567'
    }

    It 'replaces the profile sign-in method with <Name> from the command line' -ForEach @(
        @{ Name = '-DeviceLogin'; Bound = @{ DeviceLogin = [switch] $true }; Method = 'DeviceLogin' }
        @{ Name = '-CertificatePath'; Bound = @{ CertificatePath = '/certs/app.pfx' }; Method = 'CertificateFile' }
    ) {
        $options = InModuleScope SPListImport -Parameters @{ P = $ProfileSignIn; B = $Bound } {
            Get-ImportOption -BoundParameters $B -ImportProfile $P
        }
        $options.connection.certificateThumbprint | Should -BeNullOrEmpty
        InModuleScope SPListImport -Parameters @{ O = $options } { Get-ImportAuthenticationMethod $O.connection } | Should -Be $Method
        $options.connection.clientId | Should -Be '00000000-0000-0000-0000-000000000001'
    }

    It 'keeps the profile sign-in method when -DeviceLogin:$false is passed' {
        $options = InModuleScope SPListImport -Parameters @{ P = $ProfileSignIn } {
            Get-ImportOption -BoundParameters @{ DeviceLogin = [switch] $false } -ImportProfile $P
        }
        $options.connection.certificateThumbprint | Should -Be '0123456789ABCDEF0123456789ABCDEF01234567'
    }

    It 'ignores every profile sign-in setting when a connection object is passed' {
        $connection = [pscustomobject]@{ Url = 'https://contoso.sharepoint.com/sites/pmo' }
        $options = InModuleScope SPListImport -Parameters @{ P = $ProfileSignIn; C = $connection } {
            Get-ImportOption -BoundParameters @{ Connection = $C } -ImportProfile $P
        }
        $options.connection.clientId | Should -BeNullOrEmpty
        $options.connection.tenant | Should -BeNullOrEmpty
        $options.connection.certificateThumbprint | Should -BeNullOrEmpty
        $options.connection.connection.Url | Should -Be 'https://contoso.sharepoint.com/sites/pmo'
    }
}

Describe 'Read-ImportProfile' {
    It 'resolves a relative certificate path against the profile directory, not the working directory' {
        $directory = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/weekly')
        $elsewhere = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'home/user')
        $profilePath = Join-Path $directory 'profile.json'
        '{ "schemaVersion": 2, "connection": { "certificatePath": "import.pfx" } }' | Set-Content $profilePath

        Push-Location $elsewhere
        try {
            $importProfile = InModuleScope SPListImport -Parameters @{ P = $profilePath } { Read-ImportProfile -Path $P }
        } finally {
            Pop-Location
        }
        $importProfile.connection.certificatePath | Should -Be (Join-Path $directory.FullName 'import.pfx')
    }

    It 'resolves a relative source path against the profile directory' {
        $directory = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'weekly')
        $profilePath = Join-Path $directory 'profile.json'
        '{ "schemaVersion": 1, "listName": "Projects", "source": { "path": "export.xlsx" } }' | Set-Content $profilePath

        $importProfile = InModuleScope SPListImport -Parameters @{ P = $profilePath } { Read-ImportProfile -Path $P }
        $importProfile.source.path | Should -Be (Join-Path $directory.FullName 'export.xlsx')
    }
}
