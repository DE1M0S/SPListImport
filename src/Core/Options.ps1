# The options object (design D4).
#
# Precedence: built-in defaults <- import profile <- bound parameters. In a
# resume (-ResumeFrom), the earlier report's source and target sit between
# the defaults and the profile (import-resume, design D7).
# Only parameters present in $PSBoundParameters override, so an explicitly
# passed $false wins and an unbound parameter does not. Dictionary options
# (mapping, lookupKeyFields) are merged key by key.
#
# The result is read-only and laid out like the import profile:
#   siteUrl, listName, source.*, mapping, options.*, connection.*
# where connection.connection and connection.certificatePassword come from the
# command line only (a version 2 profile holds the non-secret sign-in
# settings; add-profile-connection-settings D3), plus the command-line-only
# section:
#   run.*         (execute, profile path, report, assistance, resume)

# Parameter name -> option path. Profile keys use the same paths
# (import-profiles), so precedence is computed by path.
$script:ImportOptionMap = [ordered]@{
    SiteUrl               = 'siteUrl'
    List                  = 'listName'
    Path                  = 'source.path'
    Format                = 'source.format'
    Worksheet             = 'source.worksheet'
    HeaderRow             = 'source.headerRow'
    Delimiter             = 'source.delimiter'
    Encoding              = 'source.encoding'
    RecordPath            = 'source.recordPath'
    Mapping               = 'mapping'
    Culture               = 'options.culture'
    MultiValueDelimiter   = 'options.multiValueDelimiter'
    DateFormats           = 'options.dateFormats'
    BatchSize             = 'options.batchSize'
    ContinueOnError       = 'options.continueOnError'
    LookupKeyFields       = 'options.lookupKeyFields'
    DuplicateCheckFields  = 'options.duplicateCheckFields'
    WriteMode             = 'options.writeMode'
    KeyFields             = 'options.keyFields'
    SuggestionThreshold   = 'options.suggestionThreshold'
    ResolveUserDisplayNames = 'options.resolveUserDisplayNames'
    SharePointExportValues  = 'options.sharePointExportValues'
    ReportRetentionDays   = 'options.reportRetentionDays'
    ReportRetentionRuns   = 'options.reportRetentionRuns'

    # Sign-in: from a version 2 profile or the command line, except the
    # connection object and the password ($script:CommandLineOnlyOptionPaths).
    Connection            = 'connection.connection'
    ClientId              = 'connection.clientId'
    Tenant                = 'connection.tenant'
    CertificatePath       = 'connection.certificatePath'
    CertificateThumbprint = 'connection.certificateThumbprint'
    CertificatePassword   = 'connection.certificatePassword'
    DeviceLogin           = 'connection.deviceLogin'

    # Command line only: never read from a profile.
    Execute               = 'run.execute'
    ProfilePath           = 'run.profilePath'
    ReportDirectory       = 'run.reportDirectory'
    XlsxReport            = 'run.xlsxReport'
    IncludeValuesInReport = 'run.includeValuesInReport'
    IncludeDetails        = 'run.includeDetails'
    InteractiveMapping    = 'run.interactiveMapping'
    Preview               = 'run.preview'
    PreviewCount          = 'run.previewCount'
    SaveProfile           = 'run.saveProfile'
    ResumeFrom            = 'run.resumeFrom'
    IncludeUnknown        = 'run.includeUnknown'
}

# Option paths that are merged key by key instead of replaced.
$script:MergedOptionPaths = @('mapping', 'options.lookupKeyFields')

# Sections whose values may come from a profile.
$script:ProfileSections = @('siteUrl', 'listName', 'source', 'mapping', 'options', 'connection')

# Option paths inside those sections that a profile can never set.
$script:CommandLineOnlyOptionPaths = @('connection.connection', 'connection.certificatePassword')

# Parameters that choose the sign-in method. One of them on the command line
# replaces the profile's method entirely (add-profile-connection-settings D3).
$script:SignInMethodParameters = @('CertificateThumbprint', 'CertificatePath', 'DeviceLogin')

function Get-ImportOptionDefault {
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    [ordered]@{
        siteUrl    = $null
        listName   = $null
        source     = [ordered]@{
            path       = $null
            format     = $null   # derived from the file extension when not set
            worksheet  = $null   # first worksheet
            headerRow  = $null   # first non-empty row
            delimiter  = $null   # from the format (comma for CSV, tab for TSV)
            encoding   = $null   # strict UTF-8 (tabular-sources)
            recordPath = $null   # V2/V3 hierarchical sources only
        }
        mapping    = [ordered]@{}
        options    = [ordered]@{
            culture              = 'invariant'
            multiValueDelimiter  = ';'
            dateFormats          = @()
            batchSize            = 100
            continueOnError      = $true
            lookupKeyFields      = [ordered]@{}
            duplicateCheckFields = @()
            writeMode            = 'insert'  # insert | update | upsert (item-update)
            keyFields            = @()       # needed by update and upsert
            suggestionThreshold  = 75     # percent, 50-100 (mapping-assistance)
            resolveUserDisplayNames = $false  # opt-in (user-display-name-resolution)
            sharePointExportValues  = $false  # opt-in (value-conversion "SharePoint export lookup notation")
            reportRetentionDays  = $null  # no retention unless set (report-retention)
            reportRetentionRuns  = $null
        }
        connection = [ordered]@{
            connection            = $null
            clientId              = $null
            tenant                = $null
            certificatePath       = $null
            certificateThumbprint = $null
            certificatePassword   = $null
            deviceLogin           = $false
        }
        run        = [ordered]@{
            execute               = $false
            profilePath           = $null
            reportDirectory       = './reports'
            xlsxReport            = $false  # JSON and CSV are always written
            includeValuesInReport = $false
            includeDetails        = $false  # result object only (import-command "Detailed result on request")
            interactiveMapping    = $false
            preview               = $false
            previewCount          = 10
            saveProfile           = $null
            resumeFrom            = $null
            includeUnknown        = $false
            mappingOrigin         = [ordered]@{}  # source field -> 'profile' | 'parameter' (set by Get-ImportOption)
        }
    }
}

function Set-ImportOptionValue {
    # Sets or merges one value at a dotted path in a mutable options tree.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes an in-memory dictionary only.')]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $Tree,

        [Parameter(Mandatory)]
        [string] $OptionPath,

        [AllowNull()]
        [object] $Value
    )

    $parts = $OptionPath.Split('.')
    $node = $Tree
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        $node = $node[$parts[$i]]
    }
    $leaf = $parts[-1]

    if ($OptionPath -in $script:MergedOptionPaths) {
        if ($null -eq $Value) { return }
        if ($Value -isnot [System.Collections.IDictionary]) {
            throw (New-ImportError -Name 'OptionInvalid' -TargetObject $OptionPath `
                    -Message "The option '$OptionPath' must be a dictionary of names to values.")
        }
        $merged = [ordered]@{}
        foreach ($key in $node[$leaf].Keys) { $merged[$key] = $node[$leaf][$key] }
        foreach ($key in $Value.Keys) { $merged[$key] = $Value[$key] }
        $node[$leaf] = $merged
        return
    }

    $node[$leaf] = $Value
}

function Get-ImportProfileValue {
    # Returns @{ Found = bool; Value = object } for a dotted path in a profile.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $ImportProfile,

        [Parameter(Mandatory)]
        [string] $OptionPath
    )

    $node = $ImportProfile
    foreach ($part in $OptionPath.Split('.')) {
        if ($node -isnot [System.Collections.IDictionary] -or -not $node.Contains($part)) {
            return @{ Found = $false; Value = $null }
        }
        $node = $node[$part]
    }
    @{ Found = $true; Value = $node }
}

function ConvertTo-ReadOnlyOption {
    # Recursively wraps dictionaries as read-only, case-insensitive
    # dictionaries and copies arrays, so stages cannot change the options.
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object] $InputObject
    )

    if ($InputObject -is [System.Collections.IDictionary]) {
        $copy = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($key in $InputObject.Keys) {
            $copy[[string]$key] = ConvertTo-ReadOnlyOption -InputObject $InputObject[$key]
        }
        return , [System.Collections.ObjectModel.ReadOnlyDictionary[string, object]]::new($copy)
    }
    if ($InputObject -is [array]) {
        $items = foreach ($item in $InputObject) { ConvertTo-ReadOnlyOption -InputObject $item }
        return , [System.Array]::AsReadOnly([object[]]@($items))
    }
    $InputObject
}

function Get-ImportOption {
    <#
    .SYNOPSIS
        Builds the read-only options object: defaults <- profile <- bound parameters.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $BoundParameters,

        [System.Collections.IDictionary] $ImportProfile,

        # The earlier report of a resume (Read-ImportResumeReport).
        [object] $ResumeReport
    )

    $tree = Get-ImportOptionDefault

    if ($ResumeReport) {
        $layer = Get-ImportResumeOptionLayer -ResumeReport $ResumeReport
        foreach ($optionPath in $layer.Keys) {
            Set-ImportOptionValue -Tree $tree -OptionPath $optionPath -Value $layer[$optionPath]
        }
    }

    if ($ImportProfile) {
        foreach ($parameterName in $script:ImportOptionMap.Keys) {
            $optionPath = $script:ImportOptionMap[$parameterName]
            if ($optionPath.Split('.')[0] -notin $script:ProfileSections) { continue }
            if ($optionPath -in $script:CommandLineOnlyOptionPaths) { continue }
            $entry = Get-ImportProfileValue -ImportProfile $ImportProfile -OptionPath $optionPath
            if ($entry.Found) {
                Set-ImportOptionValue -Tree $tree -OptionPath $optionPath -Value $entry.Value
            }
        }

        # A passed connection ignores the profile's sign-in settings; a sign-in
        # method on the command line replaces the profile's method.
        $defaults = (Get-ImportOptionDefault).connection
        $cleared = if ($BoundParameters.ContainsKey('Connection')) {
            'clientId', 'tenant', 'certificateThumbprint', 'certificatePath', 'deviceLogin'
        } elseif (@($script:SignInMethodParameters | Where-Object { $BoundParameters.ContainsKey($_) -and $BoundParameters[$_] }).Count -gt 0) {
            'certificateThumbprint', 'certificatePath', 'deviceLogin'
        }
        foreach ($key in $cleared) { $tree.connection[$key] = $defaults[$key] }
    }

    # Where each manual mapping comes from, for the mapping table (column-mapping).
    $origin = $tree.run.mappingOrigin
    $profileMapping = if ($ImportProfile) { (Get-ImportProfileValue -ImportProfile $ImportProfile -OptionPath 'mapping').Value }
    if ($profileMapping -is [System.Collections.IDictionary]) {
        foreach ($key in $profileMapping.Keys) { $origin[$key] = 'profile' }
    }
    if ($BoundParameters['Mapping'] -is [System.Collections.IDictionary]) {
        foreach ($key in $BoundParameters['Mapping'].Keys) { $origin[$key] = 'parameter' }
    }

    foreach ($parameterName in $script:ImportOptionMap.Keys) {
        if ($BoundParameters.ContainsKey($parameterName)) {
            $value = $BoundParameters[$parameterName]
            if ($value -is [System.Management.Automation.SwitchParameter]) { $value = $value.IsPresent }
            Set-ImportOptionValue -Tree $tree -OptionPath $script:ImportOptionMap[$parameterName] -Value $value
        }
    }

    ConvertTo-ReadOnlyOption -InputObject $tree
}
