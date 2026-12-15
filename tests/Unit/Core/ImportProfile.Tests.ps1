BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:ProfileFixtures = Join-Path $script:FixtureRoot 'profiles'

    function Get-FixtureError([string] $Name) {
        $path = Join-Path $script:ProfileFixtures $Name
        @(& (Get-Module SPListImport) { param($P) Test-ImportProfile -Path $P } $path)
    }
}

Describe 'JsonSchema.Net contract' {
    # Pins the API shape the schema layer relies on (design D2, Risks).
    It 'evaluates with list output and exposes instance pointers and keyword errors' {
        InModuleScope SPListImport {
            $loaded = Get-ImportProfileSchema
            $loaded.Schema | Should -BeOfType ([Json.Schema.JsonSchema])
            $options = [Json.Schema.EvaluationOptions]::new()
            $options.OutputFormat = [Json.Schema.OutputFormat]::List
            $node = [System.Text.Json.Nodes.JsonNode]::Parse('{ "schemaVersion": 1, "options": { "batchSize": 0 } }')

            $result = $loaded.Schema.Evaluate($node, $options)

            $result.IsValid | Should -BeFalse
            $failing = @($result.Details | Where-Object HasErrors)
            $failing.Count | Should -Be 1
            $failing[0].InstanceLocation.ToString() | Should -Be '/options/batchSize'
            $failing[0].EvaluationPath.ToString() | Should -Be '/properties/options/properties/batchSize'
            @($failing[0].Errors.Keys) | Should -Be @('minimum')
        }
    }

    It 'loads the schema again after the module is re-imported' {
        Import-Module (Join-Path $PSScriptRoot '../../../src/SPListImport.psd1') -Force
        @(Get-FixtureError 'valid/minimal.json').Count | Should -Be 0
    }
}

Describe 'Profile validation' {
    It 'accepts the valid fixture <_>' -ForEach @('minimal.json', 'full.json', 'mapping-null.json', 'token-column.json', 'connection-app-only.json', 'connection-device.json') {
        Get-FixtureError "valid/$_" | Should -BeNullOrEmpty
    }

    It 'rejects <File> at <Pointer>' -ForEach @(
        @{ File = 'missing-version.json'; Pointer = '/schemaVersion'; Message = '*Missing schemaVersion. Supported versions: 1, 2.*' }
        @{ File = 'unsupported-version.json'; Pointer = '/schemaVersion'; Message = '*Supported versions: 1, 2.*' }
        @{ File = 'unknown-key.json'; Pointer = '/worksheet'; Message = '*source.worksheet*' }
        @{ File = 'misspelled-batchsize.json'; Pointer = '/options/batchsize'; Message = "Unknown key 'batchsize'*" }
        @{ File = 'include-details.json'; Pointer = '/options/includeDetails'; Message = "Unknown key 'includeDetails'*" }
        @{ File = 'batchsize-zero.json'; Pointer = '/options/batchSize'; Message = 'Must be at least 1.' }
        @{ File = 'batchsize-1001.json'; Pointer = '/options/batchSize'; Message = 'Must be at most 1000.' }
        @{ File = 'suggestion-threshold-101.json'; Pointer = '/options/suggestionThreshold'; Message = 'Must be at most 100.' }
        @{ File = 'resolve-user-display-names-text.json'; Pointer = '/options/resolveUserDisplayNames'; Message = 'Must be a boolean.' }
        @{ File = 'sharepoint-export-values-text.json'; Pointer = '/options/sharePointExportValues'; Message = 'Must be a boolean.' }
        @{ File = 'report-retention-runs-zero.json'; Pointer = '/options/reportRetentionRuns'; Message = 'Must be at least 1.' }
        @{ File = 'write-mode-sync.json'; Pointer = '/options/writeMode'; Message = 'Must be one of: insert, update, upsert.' }
        @{ File = 'key-fields-empty.json'; Pointer = '/options/keyFields'; Message = 'Must not be an empty list.' }
        @{ File = 'key-fields-twice.json'; Pointer = '/options/keyFields'; Message = 'Must not contain the same entry twice.' }
        @{ File = 'dryrun.json'; Pointer = '/options/dryRun'; Message = '*-Execute*' }
        @{ File = 'client-secret.json'; Pointer = '/clientSecret'; Message = 'Secrets do not belong*' }
        @{ File = 'nested-password.json'; Pointer = '/source/password'; Message = 'Secrets do not belong*' }
        @{ File = 'options-certificate-path.json'; Pointer = '/options/certificatePath'; Message = 'Secrets do not belong*' }
        @{ File = 'connection-certificate-password.json'; Pointer = '/connection/certificatePassword'; Message = '*-CertificatePassword*' }
        @{ File = 'connection-in-v1.json'; Pointer = '/connection'; Message = '*need schemaVersion 2*' }
        @{ File = 'connection-two-methods.json'; Pointer = '/connection'; Message = 'Only one sign-in method may be set*' }
        @{ File = 'connection-bad-client-id.json'; Pointer = '/connection/clientId'; Message = '*GUID*' }
        @{ File = 'http-site-url.json'; Pointer = '/siteUrl'; Message = '*https*' }
        @{ File = 'unknown-culture.json'; Pointer = '/options/culture'; Message = 'Unknown culture*' }
        @{ File = 'invalid-date-format.json'; Pointer = '/options/dateFormats/1'; Message = '*date format*' }
        @{ File = 'not-an-object.json'; Pointer = ''; Message = '*JSON object at its root*' }
    ) {
        $errors = Get-FixtureError "invalid/$File"
        $errors.Count | Should -Be 1
        $errors[0].Pointer | Should -BeExactly $Pointer
        $errors[0].Message | Should -BeLike $Message
    }

    It 'reports every error of one profile at once' {
        $errors = Get-FixtureError 'invalid/several-errors.json'
        @($errors.Pointer) | Should -Be @('/foo', '/listName', '/options/batchSize', '/options/continueOnError')
    }

    It 'never echoes a secret value' {
        foreach ($file in 'client-secret.json', 'nested-password.json', 'connection-certificate-password.json') {
            $record = InModuleScope SPListImport -Parameters @{ P = (Join-Path $script:ProfileFixtures "invalid/$file") } {
                try { Read-ImportProfile -Path $P } catch { $_ }
            }
            $record.Exception.Message | Should -Not -BeLike '*FICTIONAL-SECRET-VALUE*'
            ($record.Exception.Data['ProfileErrors'].Message -join ' ') | Should -Not -BeLike '*FICTIONAL-SECRET-VALUE*'
        }
    }

    It 'matches secret-like keys case-insensitively and across separators: <_>' -ForEach @(
        'ClientSecret', 'api_key', 'Api-Key', 'accessToken', 'certificatePassword', 'CONNECTIONSTRING', 'credentials'
    ) {
        $json = '{ "schemaVersion": 1, "options": { "' + $_ + '": "x" } }'
        $errors = @(InModuleScope SPListImport -Parameters @{ J = $json } { Test-ImportProfileContent -Json $J })
        $errors.Count | Should -Be 1
        $errors[0].Message | Should -BeLike 'Secrets do not belong*'
    }

    It 'rejects dryRun at any level outside mapping, also in lookupKeyFields' {
        $json = '{ "schemaVersion": 1, "dryRun": true, "source": { "dryRun": true },
                   "options": { "lookupKeyFields": { "dryRun": "x" } }, "mapping": { "dryRun": "DryRun" } }'
        $errors = @(InModuleScope SPListImport -Parameters @{ J = $json } { Test-ImportProfileContent -Json $J })
        @($errors.Pointer) | Should -Be @('/dryRun', '/options/lookupKeyFields/dryRun', '/source/dryRun')
        $errors.Message | ForEach-Object { $_ | Should -BeLike '*-Execute*' }
    }

    It 'reports invalid JSON with its position, not its content' {
        $errors = @(InModuleScope SPListImport { Test-ImportProfileContent -Json "{`n  `"schemaVersion`": 1,`n  secret-value }" })
        $errors.Count | Should -Be 1
        $errors[0].Message | Should -Be 'The profile is not valid JSON (line 3, position 3).'
    }

    It 'rejects a file that is not valid UTF-8' {
        $path = Join-Path $TestDrive 'latin1.json'
        [System.IO.File]::WriteAllBytes($path, [byte[]](0x7B, 0x22, 0xFC, 0x22, 0x3A, 0x31, 0x7D))  # {"ü":1} in Latin-1
        $errors = @(InModuleScope SPListImport -Parameters @{ P = $path } { Test-ImportProfile -Path $P })
        $errors[0].Message | Should -Be 'The profile is not valid UTF-8.'
    }

    It 'accepts a UTF-8 byte-order mark' {
        $path = Join-Path $TestDrive 'bom.json'
        [System.IO.File]::WriteAllText($path, '{ "schemaVersion": 1 }', [System.Text.UTF8Encoding]::new($true))
        @(InModuleScope SPListImport -Parameters @{ P = $path } { Test-ImportProfile -Path $P }).Count | Should -Be 0
    }
}

Describe 'Read-ImportProfile' {
    It 'throws ProfileInvalid with every error in the message and in Exception.Data' {
        $path = Join-Path $script:ProfileFixtures 'invalid/several-errors.json'
        $record = InModuleScope SPListImport -Parameters @{ P = $path } { try { Read-ImportProfile -Path $P } catch { $_ } }

        $record.FullyQualifiedErrorId | Should -Be 'SPListImport.ProfileInvalid'
        $record.Exception.Message | Should -BeLike '*invalid (4 errors)*/foo:*/listName:*/options/batchSize:*/options/continueOnError:*'
        $record.Exception.Data['ProfileErrors'].Count | Should -Be 4
    }

    It 'throws ProfileNotFound for a missing file' {
        $record = InModuleScope SPListImport { try { Read-ImportProfile -Path 'TestDrive:/missing.json' } catch { $_ } }
        $record.FullyQualifiedErrorId | Should -Be 'SPListImport.ProfileNotFound'
    }

    It 'resolves a relative source path against the profile directory, not the working directory' {
        $directory = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'data/weekly')
        $elsewhere = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'home/user')
        $profilePath = Join-Path $directory 'profile.json'
        '{ "schemaVersion": 1, "source": { "path": "export.xlsx" } }' | Set-Content $profilePath

        Push-Location $elsewhere
        try {
            $importProfile = InModuleScope SPListImport -Parameters @{ P = $profilePath } { Read-ImportProfile -Path $P }
        } finally {
            Pop-Location
        }
        $importProfile.source.path | Should -Be (Join-Path $directory.FullName 'export.xlsx')
    }

    It 'keeps an absolute source path as given' {
        $absolute = Join-Path $TestDrive 'abs/export.csv'
        $profilePath = Join-Path $TestDrive 'abs-profile.json'
        (@{ schemaVersion = 1; source = @{ path = $absolute } } | ConvertTo-Json) | Set-Content $profilePath
        $importProfile = InModuleScope SPListImport -Parameters @{ P = $profilePath } { Read-ImportProfile -Path $P }
        $importProfile.source.path | Should -Be $absolute
    }

    It 'yields the documented defaults when the profile has no options' {
        $profilePath = Join-Path $script:ProfileFixtures 'valid/minimal.json'
        $options = InModuleScope SPListImport -Parameters @{ P = $profilePath } {
            Get-ImportOption -ImportProfile (Read-ImportProfile -Path $P) -BoundParameters @{}
        }
        $options.options.batchSize | Should -Be 100
        $options.options.continueOnError | Should -BeTrue
        $options.options.culture | Should -Be 'invariant'
        $options.options.multiValueDelimiter | Should -Be ';'
        @($options.options.duplicateCheckFields).Count | Should -Be 0
        $options.options.writeMode | Should -Be 'insert'
        @($options.options.keyFields).Count | Should -Be 0
    }

    It 'makes every value of the full profile available to the import' {
        $profilePath = Join-Path $script:ProfileFixtures 'valid/full.json'
        $options = InModuleScope SPListImport -Parameters @{ P = $profilePath } {
            Get-ImportOption -ImportProfile (Read-ImportProfile -Path $P) -BoundParameters @{}
        }
        $options.siteUrl | Should -Be 'https://contoso.sharepoint.com/sites/pmo'
        $options.source.worksheet | Should -Be 'Import'
        $options.source.headerRow | Should -Be 2
        $options.source.encoding | Should -Be 'windows-1252'
        $options.source.recordPath | Should -Be 'items'
        $options.mapping['Due Date'] | Should -Be 'DueDate'
        $options.options.culture | Should -Be 'de-DE'
        @($options.options.dateFormats) | Should -Be @('dd.MM.yyyy', 'yyyy-MM-dd')
        $options.options.batchSize | Should -Be 1000
        $options.options.continueOnError | Should -BeFalse
        $options.options.lookupKeyFields['Customer'] | Should -Be 'CustomerNumber'
        @($options.options.duplicateCheckFields) | Should -Be @('Title', 'DueDate')
        $options.options.writeMode | Should -Be 'upsert'
        $options.options.resolveUserDisplayNames | Should -BeTrue
        $options.options.sharePointExportValues | Should -BeTrue
        @($options.options.keyFields) | Should -Be @('Code', 'Year')
        $options.options.suggestionThreshold | Should -Be 85
        $options.options.reportRetentionDays | Should -Be 90
        $options.options.reportRetentionRuns | Should -Be 30
    }
}

Describe 'Invalid profile and SharePoint' {
    BeforeEach {
        Register-PnPMock
    }

    It 'never calls a PnP cmdlet when the profile is invalid' {
        $path = Join-Path $script:ProfileFixtures 'invalid/several-errors.json'
        { Import-SPListData -ProfilePath $path -Path 'TestDrive:/x.csv' -SiteUrl 'https://contoso.sharepoint.com/sites/pmo' -List 'Projects' } |
            Should -Throw -ErrorId 'SPListImport.ProfileInvalid,Import-SPListData'
        @(Get-PnPMockCall).Count | Should -Be 0
    }
}

Describe 'Documentation and example' {
    It 'documents exactly <_>' -ForEach @('profiles/example.json', 'profiles/example-unattended.json') {
        $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
        $doc = Get-Content (Join-Path $repoRoot 'docs/profiles.md') -Raw
        $match = [regex]::Match($doc, "<!-- example: $([regex]::Escape($_)) -->\r?\n``````json\r?\n(?<json>.*?)``````", 'Singleline')
        $match.Success | Should -BeTrue
        $example = Get-Content (Join-Path $repoRoot $_) -Raw
        $match.Groups['json'].Value.Replace("`r`n", "`n") | Should -BeExactly $example.Replace("`r`n", "`n")
    }

    It 'resolves the unattended example certificate path against the profiles directory' {
        $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
        $path = Join-Path $repoRoot 'profiles/example-unattended.json'
        $importProfile = InModuleScope SPListImport -Parameters @{ P = $path } { Read-ImportProfile -Path $P }
        $importProfile.schemaVersion | Should -Be 2
        $importProfile.connection.certificatePath | Should -Be (Join-Path $repoRoot 'profiles/import-app.pfx')
    }

    It 'loads the example profile without errors' {
        $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
        $path = Join-Path $repoRoot 'profiles/example.json'
        $importProfile = InModuleScope SPListImport -Parameters @{ P = $path } { Read-ImportProfile -Path $P }
        $importProfile.listName | Should -Be 'Projects'
        $importProfile.source.path | Should -Be (Join-Path $repoRoot 'profiles/projects.xlsx')
    }
}
