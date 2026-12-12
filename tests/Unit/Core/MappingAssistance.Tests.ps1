# Mapping assistance (mapping-assistance; change add-mapping-assistance):
# suggestions, the interactive dialog with a scripted prompt, the preview and
# saved profiles. No SharePoint: PnP cmdlets are mocked.

BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')
    $script:siteUrl = 'https://contoso.sharepoint.com/sites/Projects'

    function New-Descriptor {
        param([string] $InternalName, [string] $DisplayName = $InternalName, [bool] $Writable = $true, [bool] $Supported = $true)
        [pscustomobject]@{
            InternalName = $InternalName; DisplayName = $DisplayName; Type = 'Text'
            Writable = $Writable; Supported = $Supported; Required = $false; DefaultValue = $null
            ExclusionReason = if ($Writable) { $null } else { 'read-only' }
        }
    }

    function InModule([scriptblock] $Script, [object[]] $Arguments = @()) {
        & (Get-Module SPListImport) $Script @Arguments
    }

    function Get-Similarity([string] $Source, $Target) {
        InModule { param($S, $T) Get-ImportNameSimilarity -SourceName $S -Target $T } @($Source, $Target)
    }

    function Get-Mapping([string[]] $Source, [object[]] $Field, [System.Collections.IDictionary] $Manual = @{}, [System.Collections.IDictionary] $Origin = @{}) {
        InModule { param($S, $F, $M, $O) Invoke-ImportColumnMapping -SourceField $S -Field $F -Manual $M -ManualOrigin $O } @($Source, $Field, $Manual, $Origin)
    }

    function Get-Suggestion($Mapping, [object[]] $Field) {
        @(InModule { param($M, $F) Get-ImportMappingSuggestion -Mapping $M -Field $F } @($Mapping, $Field))
    }

    # A prompt that answers from a queue and records every request.
    function New-ScriptedPrompt([object[]] $Answers) {
        $script:PromptRequests = [System.Collections.Generic.List[object]]::new()
        $script:PromptAnswers = [System.Collections.Generic.Queue[object]]::new()
        foreach ($answer in $Answers) { $script:PromptAnswers.Enqueue($answer) }
        { param($Request) $script:PromptRequests.Add($Request); $script:PromptAnswers.Dequeue() }
    }

    $script:due = "F$([char]0x00E4)llig am"   # Faellig with a-umlaut
    $script:fields = @(
        New-Descriptor -InternalName 'Title'
        New-Descriptor -InternalName 'ResponsiblePerson' -DisplayName 'Responsible Person'
        New-Descriptor -InternalName 'DueDate' -DisplayName $due
        New-Descriptor -InternalName 'ProjectLead' -DisplayName 'Project Lead'
        New-Descriptor -InternalName 'Status'
        New-Descriptor -InternalName 'ResponsibleTeam' -DisplayName 'Responsible Team'
        New-Descriptor -InternalName 'ResponsiblePersonRO' -DisplayName 'Responsible Persons' -Writable $false
    )
}

Describe 'Name similarity (D1, D6)' {
    It 'scores <Source> against <Target> <Expectation>' -ForEach @(
        @{ Source = 'Responsible Persn'; Target = 'Responsible Person'; Expectation = 'at or above the threshold'; Min = 0.9; Max = 1.0 }
        @{ Source = 'Faellig am'; Target = "F$([char]0x00E4)llig am"; Expectation = 'as 1.0 (transliteration)'; Min = 1.0; Max = 1.0 }
        @{ Source = 'FAELLIG_AM'; Target = "F$([char]0x00E4)llig am"; Expectation = 'as 1.0 (case and separators)'; Min = 1.0; Max = 1.0 }
        @{ Source = 'Strasse'; Target = "Stra$([char]0x00DF)e"; Expectation = 'as 1.0 (sharp s)'; Min = 1.0; Max = 1.0 }
        @{ Source = 'Proj. Lead'; Target = 'Project Lead'; Expectation = 'at the threshold (word form)'; Min = 0.75; Max = 0.99 }
        @{ Source = 'Comment'; Target = 'Status'; Expectation = 'below the threshold'; Min = 0.0; Max = 0.74 }
        @{ Source = 'Nme'; Target = 'Name'; Expectation = 'as 0 (short name, not equal)'; Min = 0.0; Max = 0.0 }
        @{ Source = 'Nr'; Target = 'Nr.'; Expectation = 'as 1.0 (short name, equal)'; Min = 1.0; Max = 1.0 }
    ) {
        $score = Get-Similarity $Source (New-Descriptor -InternalName 'X1' -DisplayName $Target)
        $score | Should -BeGreaterOrEqual $Min
        $score | Should -BeLessOrEqual $Max
    }

    It 'also compares the decoded internal name' {
        Get-Similarity 'Project Lead' (New-Descriptor -InternalName 'Project_x0020_Lead' -DisplayName 'PL') | Should -Be 1.0
    }
}

Describe 'Suggestions' {
    It 'suggests only unmapped, writable, supported targets, at most three, by score then display name' {
        $mapping = Get-Mapping @('Title', 'Responsible Persn', 'Faellig am', 'Proj. Lead', 'Comment') $fields
        $suggestions = Get-Suggestion $mapping $fields
        @($suggestions.SourceField) | Should -Be @('Responsible Persn', 'Faellig am', 'Proj. Lead')
        $responsible = $suggestions | Where-Object SourceField -EQ 'Responsible Persn'
        $responsible.Suggestions[0].InternalName | Should -Be 'ResponsiblePerson'
        @($responsible.Suggestions.InternalName) | Should -Not -Contain 'ResponsiblePersonRO'
        @($responsible.Suggestions.InternalName) | Should -Not -Contain 'Title'
        $responsible.Suggestions.Count | Should -BeLessOrEqual 3
        ($suggestions | Where-Object SourceField -EQ 'Faellig am').Suggestions[0].Score | Should -Be 1.0
    }

    It 'never suggests a target that is already mapped' {
        $mapping = Get-Mapping @('Responsible Person', 'Responsible Persn') $fields
        $suggestions = Get-Suggestion $mapping $fields
        @($suggestions | ForEach-Object { $_.Suggestions.InternalName }) | Should -Not -Contain 'ResponsiblePerson'
    }

    It 'gives the same suggestions whatever the order of the descriptors' {
        $source = @('Responsible Persn', 'Faellig am', 'Proj. Lead')
        $expected = Get-Suggestion (Get-Mapping $source $fields) $fields | ConvertTo-Json -Depth 5
        foreach ($n in 1..5) {
            $shuffled = @($fields | Get-Random -Count $fields.Count)
            Get-Suggestion (Get-Mapping $source $shuffled) $shuffled | ConvertTo-Json -Depth 5 | Should -Be $expected
        }
    }

    It 'also suggests for ambiguous source fields' {
        $twins = @((New-Descriptor -InternalName 'Owner_1' -DisplayName 'Owner'), (New-Descriptor -InternalName 'Owner_2' -DisplayName 'Owner'))
        $mapping = Get-Mapping @('Owner') $twins
        (Get-Suggestion $mapping $twins).Suggestions.Count | Should -Be 2
    }
}

Describe 'Suggestion threshold (change add-suggestion-threshold-option)' {
    BeforeAll {
        # Fixed scores per target, so the threshold alone decides.
        $script:scored = @(
            New-Descriptor -InternalName 'A76'
            New-Descriptor -InternalName 'B65'
            New-Descriptor -InternalName 'C746'
            New-Descriptor -InternalName 'D744'
        )
        Mock -ModuleName SPListImport Get-ImportNameSimilarity {
            switch ($Target.InternalName) { 'A76' { 0.76 } 'B65' { 0.65 } 'C746' { 0.746 } 'D744' { 0.744 } }
        }
        function Get-Suggested([int] $Threshold, [object[]] $Field = $scored) {
            $mapping = Get-Mapping @('Source column') $Field
            $result = if ($Threshold) {
                @(InModule { param($M, $F, $T) Get-ImportMappingSuggestion -Mapping $M -Field $F -Threshold $T } @($mapping, $Field, $Threshold))
            } else {
                Get-Suggestion $mapping $Field
            }
            @($result | ForEach-Object { $_.Suggestions.InternalName })
        }
    }

    It 'uses 75 by default: 76 % and a score shown as 75 % are suggested, 74 % is not' {
        Get-Suggested | Should -Be @('A76', 'C746')
    }

    It 'suggests nothing at 76 % with threshold 90' {
        Get-Suggested 90 | Should -BeNullOrEmpty
    }

    It 'suggests 65 % with threshold 60' {
        Get-Suggested 60 -Field @($scored | Where-Object InternalName -In 'B65', 'D744') | Should -Be @('D744', 'B65')
        Get-Suggested 75 -Field @($scored | Where-Object InternalName -EQ 'B65') | Should -BeNullOrEmpty
    }

    It 'rejects a threshold outside 50-100' {
        { Get-Suggested 49 } | Should -Throw
        { Get-Suggested 101 } | Should -Throw
    }
}

Describe 'Dialog logic with a scripted prompt (D2, D3)' {
    BeforeAll {
        $script:source = @('Title', 'Responsible Persn', 'Faellig am', 'Proj. Lead', 'Internal Notes', 'Comment')
        $script:mapping = Get-Mapping $source $fields
        $script:suggestions = Get-Suggestion $mapping $fields

        function Invoke-Dialog([scriptblock] $Prompt) {
            InModule { param($M, $F, $S, $P) Invoke-ImportMappingDialog -Mapping $M -Field $F -Suggestion $S -PromptFunction $P } @($mapping, $fields, $suggestions, $Prompt)
        }
    }

    It 'asks about each unresolved field in source order, with progress and suggestions' {
        $prompt = New-ScriptedPrompt @(@{ Action = 'IgnoreAll' })
        $null = Invoke-Dialog $prompt
        $script:PromptRequests[0].SourceField | Should -Be 'Responsible Persn'
        $script:PromptRequests[0].Index | Should -Be 1
        $script:PromptRequests[0].Total | Should -Be 5
        $script:PromptRequests[0].Suggestions[0].InternalName | Should -Be 'ResponsiblePerson'
    }

    It 'applies accept, choose another, ignore, and ignore all remaining' {
        $prompt = New-ScriptedPrompt @(
            @{ Action = 'Map'; Target = 'ResponsiblePerson' }   # accept the suggestion
            @{ Action = 'Map'; Target = 'DueDate' }             # accept
            @{ Action = 'Map'; Target = 'Status' }              # another field from the list
            @{ Action = 'Ignore' }                              # Internal Notes
            @{ Action = 'IgnoreAll' }                           # Comment, and everything after it
        )
        $answers = Invoke-Dialog $prompt
        $answers['Responsible Persn'] | Should -Be 'ResponsiblePerson'
        $answers['Faellig am'] | Should -Be 'DueDate'
        $answers['Proj. Lead'] | Should -Be 'Status'
        $answers.Contains('Internal Notes') | Should -BeTrue
        $answers['Internal Notes'] | Should -BeNullOrEmpty
        $answers.Contains('Comment') | Should -BeTrue
        $script:PromptRequests.Count | Should -Be 5
    }

    It 'does not offer a target again once it was chosen' {
        $prompt = New-ScriptedPrompt @(@{ Action = 'Map'; Target = 'ProjectLead' }, @{ Action = 'IgnoreAll' })
        $null = Invoke-Dialog $prompt
        @($script:PromptRequests[1].Targets.InternalName) | Should -Not -Contain 'ProjectLead'
    }

    It 'rejects an answer that names a target that was not offered' {
        $prompt = New-ScriptedPrompt @(@{ Action = 'Map'; Target = 'Title' })
        { Invoke-Dialog $prompt } | Should -Throw -ErrorId 'SPListImport.MappingInvalid'
    }

    It 'stops after ignore all remaining' {
        $prompt = New-ScriptedPrompt @(@{ Action = 'IgnoreAll' })
        $answers = Invoke-Dialog $prompt
        $script:PromptRequests.Count | Should -Be 1
        @($answers.Keys) | Should -Be @('Responsible Persn', 'Faellig am', 'Proj. Lead', 'Internal Notes', 'Comment')
    }
}

Describe 'Import-SPListData with mapping assistance' {
    BeforeEach {
        Register-PnPMock -Field @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'ResponsiblePerson' -Title 'Responsible Person' -Type 'Text'
            New-PnPMockField -InternalName 'Budget' -Type 'Number'
            New-PnPMockField -InternalName 'Notes' -Type 'Note'
            New-PnPMockField -InternalName 'Status' -Type 'Text'
        ) -CurrentConnection (New-PnPMockConnection -Url $siteUrl)
        Mock -ModuleName SPListImport Get-PnPListItem { }
        Mock -ModuleName SPListImport Test-ImportInteractiveHost { $true }
        $script:reports = Join-Path $TestDrive "reports-$([guid]::NewGuid())"
        $script:source = Join-Path $TestDrive 'projects.csv'
        @(
            'Title,Responsible Persn,Budget,Notes,Internal Notes'
            'Kickoff,adele@contoso.example.com,100,short,x'
            'Review,lee@contoso.example.com,n/a,"This note is much longer than forty characters, so it is cut.",y'
            'Launch,alex@contoso.example.com,300,,z'
            'Retro,lee@contoso.example.com,400,ok,z'
            'Plan,adele@contoso.example.com,500,ok,z'
            'Spare,adele@contoso.example.com,600,ok,z'
        ) | Set-Content -LiteralPath $source -Encoding utf8NoBOM
    }

    Context 'suggestions in a non-interactive dry run (task 1.3)' {
        It 'reports the suggestion as a warning and in the report, and leaves the field unmapped' {
            Mock -ModuleName SPListImport Read-ImportMappingDecision { throw 'no prompt expected' }
            $warnings = $null
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -WarningVariable warnings 3>$null 6>$null
            @($warnings | Where-Object { "$_" -like "mapping-suggestion: Suggestion for the unmapped source field 'Responsible Persn': 'Responsible Person' (ResponsiblePerson*" }).Count | Should -Be 1
            $report = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
            $report.mappingSuggestions[0].sourceField | Should -Be 'Responsible Persn'
            $report.mappingSuggestions[0].suggestions[0].internalName | Should -Be 'ResponsiblePerson'
            $report.notes -join ' ' | Should -BeLike "*Mapping suggestion (not applied)*'Responsible Persn'*"
            @($report.options.mapping.PSObject.Properties).Count | Should -Be 0
            Test-Json -Json (Get-Content -Raw $result.ReportPath) -SchemaFile (Join-Path $RepoRoot 'schemas/import-report.schema.json') | Should -BeTrue
            Should -Invoke -ModuleName SPListImport Read-ImportMappingDecision -Times 0 -Exactly
        }

        It 'suggests nothing with -SuggestionThreshold 100 and records the threshold in the report' {
            $warnings = $null
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -SuggestionThreshold 100 -WarningVariable warnings 3>$null 6>$null
            @($warnings | Where-Object { "$_" -like 'mapping-suggestion:*' }).Count | Should -Be 0
            $report = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
            $report.options.options.suggestionThreshold | Should -Be 100
        }

        It 'records the default threshold 75 in the report' {
            $result = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports 3>$null 6>$null
            (Get-Content -Raw $result.ReportPath | ConvertFrom-Json).options.options.suggestionThreshold | Should -Be 75
        }

        It 'rejects -SuggestionThreshold 30 before connecting, naming the range' {
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -SuggestionThreshold 30 } |
                Should -Throw -ExpectedMessage '*from 50 to 100*'
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'leaves the mapping result identical to the mapping engine without suggestions' {
            $script:Captured = $null
            Mock -ModuleName SPListImport ConvertTo-ImportValue { $script:Captured = $Context }
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports 3>$null 6>$null
            $context = $script:Captured
            $plain = Get-Mapping @($context.SourceFields) @($context.Schema.Fields)
            ($context.Mapping | ConvertTo-Json -Depth 6) | Should -Be ($plain | ConvertTo-Json -Depth 6)
        }
    }

    Context 'interactive mapping (tasks 2.1 to 2.3)' {
        It 'applies the answers as interactive mappings and shows them in the mapping table' {
            $script:Answers = [System.Collections.Generic.Queue[object]]::new()
            $script:Answers.Enqueue(@{ Action = 'Map'; Target = 'ResponsiblePerson' })
            $script:Answers.Enqueue(@{ Action = 'Ignore' })
            Mock -ModuleName SPListImport Read-ImportMappingDecision { $script:Answers.Dequeue() }
            $output = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping 3>$null 6>&1
            $result = $output | Where-Object { $_.PSObject.TypeNames -contains 'SPListImport.ImportResult' }
            $table = ($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }).MessageData -join "`n"
            $table | Should -Match 'Responsible Persn\s+Responsible Person\s+ResponsiblePerson\s+Text\s+interactive'
            $table | Should -Match 'Internal Notes\s+-\s+-\s+-\s+ignored \(interactive\)'
            Should -Invoke -ModuleName SPListImport Read-ImportMappingDecision -Times 2 -Exactly
            $report = Get-Content -Raw $result.ReportPath | ConvertFrom-Json
            $report.options.mapping.'Responsible Persn' | Should -Be 'ResponsiblePerson'
            $report.options.mapping.PSObject.Properties.Name | Should -Contain 'Internal Notes'
            $report.PSObject.Properties.Name | Should -Not -Contain 'mappingSuggestions'
        }

        It 'does not ask about fields mapped by -Mapping and does not offer their targets' {
            Mock -ModuleName SPListImport Read-ImportMappingDecision { $script:Seen = $Request; @{ Action = 'IgnoreAll' } }
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -Mapping @{ 'Internal Notes' = 'ResponsiblePerson' } 3>$null 6>$null
            $Seen.SourceField | Should -Be 'Responsible Persn'
            @($Seen.Targets.InternalName) | Should -Not -Contain 'ResponsiblePerson'
            @($Seen.Suggestions.InternalName) | Should -Not -Contain 'ResponsiblePerson'
            Should -Invoke -ModuleName SPListImport Read-ImportMappingDecision -Times 1 -Exactly
        }

        It 'fails before reading any record when the session is not interactive' {
            Mock -ModuleName SPListImport Test-ImportInteractiveHost { $false }
            Mock -ModuleName SPListImport Read-ImportSource { throw 'source read' }
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping } |
                Should -Throw -ErrorId 'SPListImport.InteractiveHostRequired,*' -ExpectedMessage '*interactive session*'
            Should -Invoke -ModuleName SPListImport Read-ImportSource -Times 0 -Exactly
            Should -Invoke -ModuleName SPListImport Connect-PnPOnline -Times 0 -Exactly
        }

        It 'fails in a real pwsh -NonInteractive session before the source is touched' {
            $pwsh = (Get-Process -Id $PID).Path
            $modules = Join-Path $RepoRoot '.modules'
            $manifest = Join-Path $RepoRoot 'src/SPListImport.psd1'
            $command = @"
`$env:PSModulePath = '$modules' + [IO.Path]::PathSeparator + `$env:PSModulePath
`$WarningPreference = 'SilentlyContinue'
Import-Module '$manifest'
try { Import-SPListData -Path './does-not-exist.csv' -SiteUrl '$siteUrl' -List 'Projects' -InteractiveMapping } catch { `$_.FullyQualifiedErrorId }
"@
            $output = & $pwsh -NoProfile -NonInteractive -Command $command
            "$output" | Should -BeLike '*SPListImport.InteractiveHostRequired*'
            "$output" | Should -Not -BeLike '*SourceNotFound*'
        }
    }

    Context 'preview (tasks 3.1 and 3.2)' {
        It 'shows the first records with locators, truncated values, marked errors and their issues' {
            $output = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Preview -PreviewCount 5 `
                -Mapping @{ 'Responsible Persn' = 'ResponsiblePerson'; 'Internal Notes' = $null } 3>$null 6>&1
            $lines = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] -and $_.Tags -contains 'Preview' }).MessageData
            $lines[0] | Should -Be "Preview of 5 record(s) (converted values; '!' marks a field with an error):"
            $text = $lines -join "`n"
            foreach ($row in 2..6) { $text | Should -Match "projects\.csv, line $row\b" }
            $text | Should -Not -Match 'projects\.csv, line 7\b'
            $text | Should -Match 'This note is much longer than forty c\.\.\.'
            $text | Should -Not -Match 'so it is cut'
            $text | Should -Match '!n/a'
            $text | Should -Match 'projects\.csv, line 3 \[Budget\] Error number-invalid'
        }

        It 'is shown before the confirmation of a real import, and nothing is written when it is declined' {
            $output = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Preview -Execute -WhatIf `
                -Mapping @{ 'Responsible Persn' = 'ResponsiblePerson'; 'Internal Notes' = $null } 3>$null 6>&1
            @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] -and $_.Tags -contains 'Preview' }).Count | Should -BeGreaterThan 0
            Should -Invoke -ModuleName SPListImport Add-PnPListItem -Times 0 -Exactly

            Mock -ModuleName SPListImport New-PnPBatch { [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch]) }
            Mock -ModuleName SPListImport Invoke-PnPBatch { foreach ($n in 1..5) { [pscustomobject]@{ HttpStatusCode = 201; ResponseJson = "{`"Id`":$n}" } } }
            $stream = @(Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -Preview -Execute -Confirm:$false -Verbose `
                    -Mapping @{ 'Responsible Persn' = 'ResponsiblePerson'; 'Internal Notes' = $null } 3>$null 4>&1 6>&1)
            $previewAt = [array]::FindIndex($stream, [Predicate[object]] { param($o) $o -is [System.Management.Automation.InformationRecord] -and $o.Tags -contains 'Preview' })
            $confirmAt = [array]::FindIndex($stream, [Predicate[object]] { param($o) $o -is [System.Management.Automation.VerboseRecord] -and $o.Message -like '*Create 5 list item(s)*' })
            $previewAt | Should -BeGreaterOrEqual 0
            $confirmAt | Should -BeGreaterThan $previewAt
        }

        It 'rejects -PreviewCount without -Preview' {
            { Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -PreviewCount 3 } | Should -Throw -ErrorId 'SPListImport.OptionInvalid,*'
        }
    }

    Context 'saving the mapping as a profile (tasks 4.1 and 4.2)' {
        BeforeEach {
            $script:Answers = [System.Collections.Generic.Queue[object]]::new()
            $script:Answers.Enqueue(@{ Action = 'Map'; Target = 'ResponsiblePerson' })
            $script:Answers.Enqueue(@{ Action = 'Ignore' })
            Mock -ModuleName SPListImport Read-ImportMappingDecision { $script:Answers.Dequeue() }
            $script:profilePath = Join-Path $TestDrive "projects-$([guid]::NewGuid()).profile.json"
        }

        It 'writes the site, list, source options and confirmed mapping as version 1 when there are no sign-in settings' {
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -Delimiter ',' -SaveProfile $profilePath 3>$null 6>$null
            $text = Get-Content -Raw -LiteralPath $profilePath
            $expected = [ordered]@{
                schemaVersion = 1
                siteUrl       = $siteUrl
                listName      = 'Projects'
                source        = [ordered]@{ delimiter = ',' }
                mapping       = [ordered]@{ 'Responsible Persn' = 'ResponsiblePerson'; 'Internal Notes' = $null }
            }
            $text | Should -Be ((ConvertTo-Json $expected -Depth 5) + "`n")
            [System.IO.File]::ReadAllBytes($profilePath)[0] | Should -Not -Be 0xEF   # no BOM
            $text | Should -Not -Match '(?i)password|secret|token|credential|certificate|clientId|tenant'
        }

        It 'writes version 2 with client ID, tenant and the full certificate path, and never the password' {
            Push-Location $TestDrive
            try {
                $password = ConvertTo-SecureString 'FICTIONAL-CERT-PASSWORD-8e1' -AsPlainText -Force
                $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                    -ClientId '00000000-0000-0000-0000-000000000001' -Tenant 'contoso.onmicrosoft.com' `
                    -CertificatePath 'certs/import.pfx' -CertificatePassword $password -SaveProfile $profilePath 3>$null 6>$null
            } finally {
                Pop-Location
            }
            $text = Get-Content -Raw -LiteralPath $profilePath
            $saved = $text | ConvertFrom-Json -AsHashtable
            $saved.schemaVersion | Should -Be 2
            $saved.connection.Keys | Sort-Object | Should -Be @('certificatePath', 'clientId', 'tenant')
            $saved.connection.clientId | Should -Be '00000000-0000-0000-0000-000000000001'
            $saved.connection.tenant | Should -Be 'contoso.onmicrosoft.com'
            $saved.connection.certificatePath | Should -Be (Join-Path $TestDrive 'certs/import.pfx')
            $text | Should -Not -Match '(?i)password|secret|token|FICTIONAL'
            @(InModuleScope SPListImport -Parameters @{ P = $profilePath } { Test-ImportProfile -Path $P }) | Should -BeNullOrEmpty
        }

        It 'writes version 1 without connection settings when an existing connection object was used' {
            $null = Import-SPListData -Path $source -Connection (New-PnPMockConnection -Url $siteUrl) -List 'Projects' `
                -ReportDirectory $reports -InteractiveMapping -SaveProfile $profilePath 3>$null 6>$null
            $saved = Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json -AsHashtable
            $saved.schemaVersion | Should -Be 1
            $saved.Keys | Should -Not -Contain 'connection'
            $saved.siteUrl | Should -Be $siteUrl
        }

        It 'leaves an existing file unchanged when the overwrite is not confirmed' {
            'existing profile' | Set-Content -LiteralPath $profilePath -NoNewline
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -SaveProfile $profilePath -WhatIf 3>$null 6>$null
            Get-Content -Raw -LiteralPath $profilePath | Should -Be 'existing profile'
        }

        It 'overwrites an existing file after confirmation' {
            'existing profile' | Set-Content -LiteralPath $profilePath -NoNewline
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -SaveProfile $profilePath -Confirm:$false 3>$null 6>$null
            (Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json).mapping.'Responsible Persn' | Should -Be 'ResponsiblePerson'
        }

        It 'creates nothing under -WhatIf' {
            $null = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -SaveProfile $profilePath -WhatIf 3>$null 6>$null
            Test-Path -LiteralPath $profilePath | Should -BeFalse
        }

        It 'gives the same mapping without any prompt when the saved profile is used again' {
            $first = Import-SPListData -Path $source -SiteUrl $siteUrl -List 'Projects' -ReportDirectory $reports -InteractiveMapping `
                -SaveProfile $profilePath 3>$null 6>$null
            $second = Import-SPListData -Path $source -ProfilePath $profilePath -ReportDirectory $reports 3>$null 6>$null
            Should -Invoke -ModuleName SPListImport Read-ImportMappingDecision -Times 2 -Exactly   # the first run only
            $a = (Get-Content -Raw $first.ReportPath | ConvertFrom-Json).options.mapping | ConvertTo-Json -Compress
            $b = (Get-Content -Raw $second.ReportPath | ConvertFrom-Json).options.mapping | ConvertTo-Json -Compress
            $b | Should -Be $a
            $second.Valid | Should -Be $first.Valid
            $second.Invalid | Should -Be $first.Invalid
        }
    }
}
