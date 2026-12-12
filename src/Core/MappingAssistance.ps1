# Mapping assistance (mapping-assistance, change add-mapping-assistance).
#
#   Get-ImportNameSimilarity     Levenshtein ratio over normalized name forms (D1, D6)
#   Get-ImportMappingSuggestion  up to three ranked targets per unresolved source field
#   Invoke-ImportMappingDialog   asks about each unresolved field through a prompt
#                                function (D2); answers become 'interactive' manual
#                                mappings (D3)
#   Write-ImportPreview          the first N candidate records with converted values (D4)
#   Save-ImportProfile           writes the confirmed mapping as a profile (D5)
#
# Suggestions are never applied on their own: only a dialog answer or a manual
# mapping changes the mapping.

$script:MappingSuggestionDefaultThreshold = 75   # percent; option suggestionThreshold
$script:MappingSuggestionLimit = 3
$script:MappingUnresolvedOrigins = @('unmapped', 'ambiguous', 'conflict')
$script:PreviewCellWidth = 40

function Get-ImportNameForm {
    <#
    .SYNOPSIS
        The forms of a name that similarity compares (D1, D6): the
        column-mapping normalization, its transliterated variant (ae/oe/ue/ss),
        and both with word breaks kept.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([AllowNull()] [AllowEmptyString()] [string] $Name)

    if (-not $Name) { return [pscustomobject]@{ Compact = ''; Transliterated = ''; Forms = @() } }
    $decoded = [System.Xml.XmlConvert]::DecodeName($Name)
    $transliterated = $decoded
    # A-, O-, U-umlaut (upper and lower case) and sharp s, as character codes (ASCII source file).
    foreach ($pair in @(@(0x00C4, 'Ae'), @(0x00D6, 'Oe'), @(0x00DC, 'Ue'), @(0x00E4, 'ae'), @(0x00F6, 'oe'), @(0x00FC, 'ue'), @(0x00DF, 'ss'))) {
        $transliterated = $transliterated.Replace([string][char] $pair[0], $pair[1])
    }
    $compact = ConvertTo-ImportNormalizedName $decoded
    $compactTranslit = ConvertTo-ImportNormalizedName $transliterated
    $forms = [System.Collections.Generic.List[string]]::new()
    foreach ($form in @($compact, $compactTranslit, (ConvertTo-ImportNormalizedWordText $decoded), (ConvertTo-ImportNormalizedWordText $transliterated))) {
        if ($form -and -not $forms.Contains($form)) { $forms.Add($form) }
    }
    [pscustomobject]@{ Compact = $compact; Transliterated = $compactTranslit; Forms = $forms.ToArray() }
}

function ConvertTo-ImportNormalizedWordText {
    # Like ConvertTo-ImportNormalizedName, but every run of other characters
    # becomes one space: 'Proj. Lead' -> 'proj lead'.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $Text)
    if (-not $Text) { return '' }
    $words = [regex]::Split($Text, '[^\p{L}\p{Nd}]+') | Where-Object { $_ } | ForEach-Object { ConvertTo-ImportNormalizedName $_ }
    (@($words | Where-Object { $_ }) -join ' ')
}

function Get-ImportLevenshteinDistance {
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Left, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Right)
    if ($Left.Length -eq 0) { return $Right.Length }
    if ($Right.Length -eq 0) { return $Left.Length }
    $previous = [int[]]::new($Right.Length + 1)
    $current = [int[]]::new($Right.Length + 1)
    for ($j = 0; $j -le $Right.Length; $j++) { $previous[$j] = $j }
    for ($i = 1; $i -le $Left.Length; $i++) {
        $current[0] = $i
        for ($j = 1; $j -le $Right.Length; $j++) {
            $cost = if ($Left[$i - 1] -eq $Right[$j - 1]) { 0 } else { 1 }
            $current[$j] = [Math]::Min([Math]::Min($current[$j - 1] + 1, $previous[$j] + 1), $previous[$j - 1] + $cost)
        }
        $swap = $previous; $previous = $current; $current = $swap
    }
    $previous[$Right.Length]
}

function Get-ImportNameSimilarity {
    <#
    .SYNOPSIS
        Similarity of a source field name and a target field (0..1): the best
        Levenshtein ratio over the target's display name and decoded internal
        name and every name form (D1, D6). Names equal after transliteration
        score 1.0. Source names shorter than 4 characters score 0 unless they
        are equal after transliteration.
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param([Parameter(Mandatory)] [string] $SourceName, [Parameter(Mandatory)] $Target)

    $source = Get-ImportNameForm $SourceName
    if (-not $source.Compact) { return 0.0 }
    $best = 0.0
    foreach ($targetName in @($Target.DisplayName, $Target.InternalName)) {
        $form = Get-ImportNameForm $targetName
        if (-not $form.Compact) { continue }
        if ($form.Transliterated -eq $source.Transliterated -or $form.Compact -eq $source.Compact) { return 1.0 }
        if ($source.Compact.Length -lt 4) { continue }
        foreach ($left in $source.Forms) {
            foreach ($right in $form.Forms) {
                $length = [Math]::Max($left.Length, $right.Length)
                $ratio = 1.0 - (Get-ImportLevenshteinDistance -Left $left -Right $right) / $length
                if ($ratio -gt $best) { $best = $ratio }
            }
        }
    }
    [Math]::Round($best, 4)
}

function Get-ImportUnresolvedSourceField {
    # Source fields the deterministic mapping left unmapped, ambiguous or in conflict.
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)] $Mapping)
    @($Mapping.Rows | Where-Object { $_.SourceField -and $_.Origin -in $script:MappingUnresolvedOrigins } | ForEach-Object { $_.SourceField })
}

function Get-ImportAvailableTarget {
    # Writable, supported targets no source field is mapped to, sorted by display name.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Mapping, [AllowEmptyCollection()] [object[]] $Field = @())
    $mapped = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $Mapping.Rows) {
        if ($row.SourceField -and $row.TargetType -and $row.TargetInternalName) { $null = $mapped.Add($row.TargetInternalName) }
    }
    @($Field | Where-Object { $_.Writable -and $_.Supported -and -not $mapped.Contains($_.InternalName) } |
            Sort-Object -Property @{ e = { $_.DisplayName } }, @{ e = { $_.InternalName } } -CaseSensitive)
}

function Get-ImportMappingSuggestion {
    <#
    .SYNOPSIS
        For every unresolved source field, up to three available targets at or
        above the threshold, by score (descending), then display name and
        internal name. Fields without a suggestion are left out.
        The threshold is a whole percentage (50-100) and is compared with the
        score rounded as it is displayed, so a target shown as "75%" is
        suggested at threshold 75 (change add-suggestion-threshold-option, D1).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Mapping,
        [AllowEmptyCollection()] [object[]] $Field = @(),
        [ValidateRange(50, 100)] [int] $Threshold = $script:MappingSuggestionDefaultThreshold
    )
    $available = @(Get-ImportAvailableTarget -Mapping $Mapping -Field $Field)
    foreach ($sourceField in Get-ImportUnresolvedSourceField -Mapping $Mapping) {
        $scored = foreach ($target in $available) {
            $score = Get-ImportNameSimilarity -SourceName $sourceField -Target $target
            if ([int] [Math]::Round($score * 100) -ge $Threshold) {
                [pscustomobject]@{ InternalName = $target.InternalName; DisplayName = $target.DisplayName; Score = $score }
            }
        }
        $top = @($scored | Sort-Object -Property @{ e = { $_.Score }; Descending = $true }, @{ e = { $_.DisplayName } }, @{ e = { $_.InternalName } } -CaseSensitive |
                Select-Object -First $script:MappingSuggestionLimit)
        if ($top.Count -eq 0) { continue }
        [pscustomobject]@{ PSTypeName = 'SPListImport.MappingSuggestion'; SourceField = $sourceField; Suggestions = $top }
    }
}

function Format-ImportMappingSuggestion {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $Suggestion)
    $targets = ($Suggestion.Suggestions | ForEach-Object { "'$($_.DisplayName)' ($($_.InternalName), $([int] [Math]::Round($_.Score * 100))%)" }) -join ', '
    "Suggestion for the unmapped source field '$($Suggestion.SourceField)': $targets. Not applied: confirm it with " +
    "-InteractiveMapping or -Mapping @{ '$($Suggestion.SourceField)' = '$($Suggestion.Suggestions[0].InternalName)' }."
}

# --- Interactive dialog (D2, D3) ----------------------------------------------

function Test-ImportInteractiveHost {
    # $true when the session can read user input (D2).
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not [Environment]::UserInteractive) { return $false }
    foreach ($argument in [Environment]::GetCommandLineArgs()) {
        if ($argument -match '^[-/]noni(n(t(e(r(a(c(t(i(v(e)?)?)?)?)?)?)?)?)?)?$') { return $false }
    }
    $true
}

function Invoke-ImportMappingDialog {
    <#
    .SYNOPSIS
        Asks about each unresolved source field and returns the answers as
        manual mappings: source field -> target internal name, or $null to
        ignore. Targets chosen earlier in the dialog are not offered again.
    .PARAMETER PromptFunction
        Gets one request { SourceField; Index; Total; Suggestions; Targets }
        and returns @{ Action = 'Map'; Target = '<internal name>' },
        @{ Action = 'Ignore' } or @{ Action = 'IgnoreAll' }.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)] $Mapping,
        [AllowEmptyCollection()] [object[]] $Field = @(),
        [AllowEmptyCollection()] [object[]] $Suggestion = @(),
        [Parameter(Mandatory)] [scriptblock] $PromptFunction
    )
    $answers = [ordered]@{}
    $unresolved = @(Get-ImportUnresolvedSourceField -Mapping $Mapping)
    $available = [System.Collections.Generic.List[object]]::new()
    foreach ($target in Get-ImportAvailableTarget -Mapping $Mapping -Field $Field) { $available.Add($target) }
    $ignoreRest = $false
    for ($i = 0; $i -lt $unresolved.Count; $i++) {
        $sourceField = $unresolved[$i]
        if ($ignoreRest) { $answers[$sourceField] = $null; continue }
        $offered = @($Suggestion | Where-Object { $_.SourceField -eq $sourceField } | ForEach-Object { $_.Suggestions } |
                Where-Object { $name = $_.InternalName; @($available | Where-Object InternalName -EQ $name).Count -gt 0 })
        $request = [pscustomobject]@{
            SourceField = $sourceField
            Index       = $i + 1
            Total       = $unresolved.Count
            Suggestions = $offered
            Targets     = @($available)
        }
        $answer = & $PromptFunction $request
        switch ("$($answer.Action)") {
            'Map' {
                $chosen = @($available | Where-Object { $_.InternalName -eq "$($answer.Target)" })
                if ($chosen.Count -ne 1) {
                    throw (New-ImportError -Name 'MappingInvalid' -Category InvalidArgument `
                            -Message "The interactive answer for '$sourceField' names '$($answer.Target)', which is not an offered target.")
                }
                $answers[$sourceField] = $chosen[0].InternalName
                $null = $available.Remove($chosen[0])
            }
            'Ignore' { $answers[$sourceField] = $null }
            'IgnoreAll' { $answers[$sourceField] = $null; $ignoreRest = $true }
            default {
                throw (New-ImportError -Name 'MappingInvalid' -Category InvalidArgument `
                        -Message "The interactive answer for '$sourceField' is not one of Map, Ignore, IgnoreAll.")
            }
        }
    }
    $answers
}

function Read-ImportMappingDecision {
    <#
    .SYNOPSIS
        The console prompt of the dialog (D2): one menu per source field.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Request)
    $ui = $Host.UI
    $ui.WriteLine("[$($Request.Index)/$($Request.Total)] Source field '$($Request.SourceField)' is not mapped.")
    $choices = [System.Collections.ObjectModel.Collection[System.Management.Automation.Host.ChoiceDescription]]::new()
    $n = 0
    foreach ($suggestion in $Request.Suggestions) {
        $n++
        $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new(
                "&$n $($suggestion.DisplayName)", "Map to '$($suggestion.DisplayName)' ($($suggestion.InternalName), $([int] [Math]::Round($suggestion.Score * 100))% similar)"))
    }
    $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new('&Other field', 'Choose any unmapped writable field from a list'))
    $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new('&Ignore', 'Do not import this source field'))
    $choices.Add([System.Management.Automation.Host.ChoiceDescription]::new('Ignore &all remaining', 'Ignore this and every later unmapped source field'))
    $default = if ($n -gt 0) { 0 } else { $n + 1 }
    $index = $ui.PromptForChoice('Map source field', "Map '$($Request.SourceField)' to:", $choices, $default)
    if ($index -lt $n) { return @{ Action = 'Map'; Target = $Request.Suggestions[$index].InternalName } }
    if ($index -eq $n + 1) { return @{ Action = 'Ignore' } }
    if ($index -eq $n + 2) { return @{ Action = 'IgnoreAll' } }

    $targets = @($Request.Targets)
    if ($targets.Count -eq 0) {
        $ui.WriteLine('No unmapped writable field is left; the source field is ignored.')
        return @{ Action = 'Ignore' }
    }
    for ($t = 0; $t -lt $targets.Count; $t++) {
        $ui.WriteLine(('  {0,3}  {1} ({2}, {3})' -f ($t + 1), $targets[$t].DisplayName, $targets[$t].InternalName, $targets[$t].Type))
    }
    $ui.Write("Field number (empty to ignore '$($Request.SourceField)'): ")
    while ($true) {
        $text = $ui.ReadLine()
        $number = 0
        if ([int]::TryParse("$text".Trim(), [ref] $number) -and $number -ge 1 -and $number -le $targets.Count) {
            return @{ Action = 'Map'; Target = $targets[$number - 1].InternalName }
        }
        if (-not "$text".Trim()) { return @{ Action = 'Ignore' } }
        $ui.Write("Enter a number from 1 to $($targets.Count), or nothing to ignore the field: ")
    }
}

# --- Preview (D4) --------------------------------------------------------------

function ConvertTo-ImportPreviewCell {
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] $Value, [string] $Delimiter = '; ')
    $text = if ($null -eq $Value) { '' } else { ConvertTo-ImportFailedRecordText -Value $Value -Delimiter $Delimiter }
    $text = ($text -replace '\s+', ' ').Trim()
    if ($text.Length -gt $script:PreviewCellWidth) { $text = $text.Substring(0, $script:PreviewCellWidth - 3) + '...' }
    $text
}

function Format-ImportPreview {
    <#
    .SYNOPSIS
        Text lines of the preview: one row per record (locator, status, one
        column per mapped target), cells with an error marked '!', the issues
        listed below.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context, [ValidateRange(1, 1000)] [int] $Count = 10)
    $rows = @(Get-ImportMappedRow -Mapping $Context.Mapping)
    $records = @($Context.Records | Where-Object { $_.Status -ne 'Empty' } | Select-Object -First $Count)
    "Preview of $($records.Count) record(s) (converted values; '!' marks a field with an error):"
    $table = foreach ($record in $records) {
        $line = [ordered]@{ Record = $record.Locator.Display; Status = $record.Status }
        foreach ($row in $rows) {
            $field = $row.TargetInternalName
            $errors = @($record.Issues | Where-Object { $_.Severity -eq 'Error' -and $_.Field -eq $field })
            $values = Get-ObjectPropertyValue $record 'Values'
            $line[$field] = if ($errors.Count -gt 0) {
                $source = if ($record.Fields.Contains($row.SourceField)) { $record.Fields[$row.SourceField] } else { $null }
                '!' + (ConvertTo-ImportPreviewCell $source)
            } elseif ($values -and $values.Contains($field)) {
                ConvertTo-ImportPreviewCell $values[$field]
            } else { '' }
        }
        [pscustomobject] $line
    }
    if ($table) { ($table | Format-Table -AutoSize | Out-String -Width 1000).Trim("`r", "`n") -split '\r?\n' }
    foreach ($record in $records) {
        foreach ($issue in $record.Issues) {
            $field = if ($issue.Field) { " [$($issue.Field)]" } else { '' }
            "  $($record.Locator.Display)$field $($issue.Severity) $($issue.Code): $($issue.Message)"
        }
    }
}

function Write-ImportPreview {
    # Shows the preview (visible without -InformationAction; redirect with 6>).
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $count = [int] (Get-ObjectPropertyValue $Context.Options.run 'previewCount')
    if ($count -lt 1) { $count = 10 }
    foreach ($line in Format-ImportPreview -Context $Context -Count $count) {
        Write-Information -MessageData $line -Tags 'SPListImport', 'Preview' -InformationAction Continue
    }
}

# --- Save profile (D5) ---------------------------------------------------------

function Get-ImportProfileDocument {
    # The profile to save: schemaVersion, site, list, the non-secret sign-in
    # settings, set source options (no path), and the manual mapping (ignored
    # fields as null). Version 2 only when it writes connection settings, so
    # other profiles stay readable by older versions
    # (add-profile-connection-settings D4). Never reads the password.
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $options = $Context.Options
    $document = [ordered]@{ schemaVersion = 1 }
    $connection = Get-ObjectPropertyValue $options.connection 'connection'
    $site = if ($connection) { "$(Get-ObjectPropertyValue $connection 'Url')" } else { "$($options.siteUrl)" }
    if ($site) { $document.siteUrl = $site }
    if ($options.listName) { $document.listName = "$($options.listName)" }
    if (-not $connection) {
        $signIn = [ordered]@{}
        foreach ($key in 'clientId', 'tenant') {
            $value = Get-ObjectPropertyValue $options.connection $key
            if ($value) { $signIn[$key] = "$value" }
        }
        switch (Get-ImportAuthenticationMethod $options.connection) {
            'CertificateThumbprint' { $signIn.certificateThumbprint = "$($options.connection.certificateThumbprint)" }
            'CertificateFile' {
                $signIn.certificatePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
                    "$($options.connection.certificatePath)")
            }
            'DeviceLogin' { $signIn.deviceLogin = $true }
        }
        if ($signIn.Count -gt 0) {
            $document.schemaVersion = $script:ProfileConnectionSchemaVersion
            $document.connection = $signIn
        }
    }
    $source = [ordered]@{}
    foreach ($key in 'format', 'worksheet', 'headerRow', 'delimiter', 'encoding', 'recordPath') {
        $value = Get-ObjectPropertyValue $options.source $key
        if ($null -ne $value -and "$value" -ne '') { $source[$key] = if ($key -eq 'headerRow') { [int] $value } else { "$value" } }
    }
    if ($source.Count -gt 0) { $document.source = $source }
    $mapping = [ordered]@{}
    $manual = $Context['ManualMapping']
    if (-not $manual) { $manual = $options.mapping }
    foreach ($key in $manual.Keys) {
        $mapping["$key"] = if ($null -eq $manual[$key]) { $null } else { "$($manual[$key])" }
    }
    $document.mapping = $mapping
    $document
}

function Save-ImportProfile {
    <#
    .SYNOPSIS
        Writes the confirmed mapping as an import profile (-SaveProfile).
        Overwriting an existing file needs the ShouldProcess confirmation;
        -WhatIf writes nothing. Returns the path, or $null if nothing was written.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '',
        Justification = 'Calls ShouldProcess on the calling cmdlet (Import-SPListData) before overwriting.')]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [System.Management.Automation.PSCmdlet] $Cmdlet
    )
    $path = "$(Get-ObjectPropertyValue $Context.Options.run 'saveProfile')"
    if (-not $path) {
        throw (New-ImportError -Name 'OptionInvalid' -Category InvalidArgument -Message '-SaveProfile needs a file path.')
    }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    $document = Get-ImportProfileDocument -Context $Context
    $json = (ConvertTo-Json -InputObject $document -Depth 10) + "`n"

    # Never write a profile the importer would reject.
    $problems = @(Test-ImportProfileContent -Json $json)
    if ($problems.Count -gt 0) {
        throw (New-ImportError -Name 'ProfileInvalid' -Category InvalidData -TargetObject $path `
                -Message ("The profile to save would be invalid, so it was not written: " +
                    (($problems | ForEach-Object { "$($_.Pointer): $($_.Message)" }) -join '; ')))
    }

    if (Test-Path -LiteralPath $full -PathType Container) {
        throw (New-ImportError -Name 'OptionInvalid' -Category InvalidArgument -TargetObject $path `
                -Message "-SaveProfile names a directory, not a file: '$path'.")
    }
    if (Test-Path -LiteralPath $full) {
        if (-not $Cmdlet.ShouldProcess($full, 'Overwrite the import profile')) {
            Write-Information -MessageData "The profile '$path' was not overwritten." -Tags 'SPListImport', 'Profile' -InformationAction Continue
            return $null
        }
    } elseif ($WhatIfPreference) {
        Write-Information -MessageData "What if: the profile '$path' would be created." -Tags 'SPListImport', 'Profile' -InformationAction Continue
        return $null
    }
    $directory = [System.IO.Path]::GetDirectoryName($full)
    if ($directory -and -not (Test-Path -LiteralPath $directory)) { $null = New-Item -ItemType Directory -Path $directory -WhatIf:$false -Confirm:$false }
    [System.IO.File]::WriteAllText($full, $json, [System.Text.UTF8Encoding]::new($false))
    Write-Information -MessageData "Saved the import profile: $full" -Tags 'SPListImport', 'Profile' -InformationAction Continue
    $full
}
