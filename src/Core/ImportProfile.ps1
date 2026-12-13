# Import profile loading and validation (import-profiles).
#
# Two layers, one error list (design D2):
#   1. Schema layer: schemas/import-profile.schema.json, evaluated with
#      JsonSchema.Net (bundled with PowerShell) in list output mode, so every
#      error is reported with its JSON pointer.
#   2. Rule layer: what JSON Schema cannot say clearly. Secret-like keys and
#      dryRun/execute and includeUnknown/resumeFrom get their own messages, culture names and date formats are
#      checked with .NET.
# Errors are merged by pointer; the rule message wins because it explains why.
# Messages never contain profile values (design D3).

$script:ImportProfileSchemaPath = [System.IO.Path]::GetFullPath(
    (Join-Path $PSScriptRoot '..' '..' 'schemas' 'import-profile.schema.json'))
$script:SupportedProfileSchemaVersion = @(1, 2)
# The first version that accepts the connection object (import-profiles).
$script:ProfileConnectionSchemaVersion = 2
$script:ImportProfileSchemaCache = $null

# Key names that look like secrets (matched after removing non-alphanumerics,
# so client_secret, api-key and ApiKey all match).
$script:ProfileSecretKeyPattern = 'password|secret|token|credential|apikey|accesskey|privatekey|connectionstring|certificate'

# The only keys that match the pattern but are allowed: non-secret sign-in
# settings, at exactly these pointers (add-profile-connection-settings D2).
$script:ProfileSecretKeyExemption = @('/connection/certificateThumbprint', '/connection/certificatePath')

# Sign-in method keys of the connection object; at most one may be set.
$script:ProfileSignInMethodKey = @('certificateThumbprint', 'certificatePath', 'deviceLogin')

function Get-ImportProfileSchema {
    # Returns @{ Schema = [Json.Schema.JsonSchema]; Document = hashtable }, loaded once.
    [CmdletBinding()]
    param()

    if ($script:ImportProfileSchemaCache) { return $script:ImportProfileSchemaCache }

    if (-not ('Json.Schema.JsonSchema' -as [type])) {
        Add-Type -Path (Join-Path $PSHOME 'JsonSchema.Net.dll')
    }
    $text = [System.IO.File]::ReadAllText($script:ImportProfileSchemaPath)
    # FromText, not FromFile: FromFile registers the schema URI globally, and a
    # second module import in the same session would collide.
    $script:ImportProfileSchemaCache = @{
        Schema   = [Json.Schema.JsonSchema]::FromText($text)
        Document = $text | ConvertFrom-Json -AsHashtable
    }
    $script:ImportProfileSchemaCache
}

function ConvertFrom-JsonPointerSegment {
    param([string] $Segment)
    $Segment.Replace('~1', '/').Replace('~0', '~')
}

function ConvertTo-JsonPointerSegment {
    param([string] $Segment)
    $Segment.Replace('~', '~0').Replace('/', '~1')
}

function Get-JsonPointerTarget {
    # Follows a JSON pointer through nested hashtables/lists. Returns
    # @{ Found; Value }.
    param([AllowNull()] $Document, [string] $Pointer)

    $node = $Document
    if ($Pointer) {
        foreach ($raw in $Pointer.Substring(1).Split('/')) {
            $segment = ConvertFrom-JsonPointerSegment $raw
            if ($node -is [System.Collections.IDictionary] -and $node.Contains($segment)) {
                $node = $node[$segment]
            } elseif ($node -is [System.Collections.IList] -and $segment -match '^\d+$' -and
                [int] $segment -lt $node.Count) {
                $node = $node[[int] $segment]
            } else {
                return @{ Found = $false; Value = $null }
            }
        }
    }
    @{ Found = $true; Value = $node }
}

function Format-ImportProfileSchemaMessage {
    # Builds a value-free message for one JsonSchema.Net error.
    param(
        [string] $Keyword,
        [string] $InstancePointer,
        [AllowNull()] $SchemaNode
    )

    $leaf = if ($InstancePointer) { ConvertFrom-JsonPointerSegment ($InstancePointer.Split('/')[-1]) } else { '' }
    $description = if ($SchemaNode -is [System.Collections.IDictionary]) { $SchemaNode['description'] } else { $null }

    switch ($Keyword) {
        'additionalProperties' {
            if ($InstancePointer -eq '/worksheet') {
                # The req-de.md section 6 layout had worksheet at the root.
                return "Unknown key 'worksheet'. Source options belong in the source object: use source.worksheet."
            }
            return "Unknown key '$leaf'. See docs/profiles.md for the keys a profile may contain."
        }
        'type' {
            if (-not $InstancePointer) { return 'The profile must contain a JSON object at its root.' }
            $types = @($SchemaNode['type']) | ForEach-Object { if ($_ -eq 'integer') { 'a whole number' } else { "a $_" } }
            return "Must be $($types -join ' or ')."
        }
        'minimum' { return "Must be at least $($SchemaNode['minimum'])." }
        'maximum' { return "Must be at most $($SchemaNode['maximum'])." }
        'minLength' {
            if ($SchemaNode['minLength'] -eq 1) { return 'Must not be empty.' }
            return "Must have at least $($SchemaNode['minLength']) characters."
        }
        'const' { return "Must be $($SchemaNode['const'])." }
        'enum' { return "Must be one of: $(@($SchemaNode['enum']) -join ', ')." }
        'minItems' {
            if ($SchemaNode['minItems'] -eq 1) { return 'Must not be an empty list.' }
            return "Must have at least $($SchemaNode['minItems']) entries."
        }
        'uniqueItems' { return 'Must not contain the same entry twice.' }
        'pattern' {
            if ($description) { return "Has an invalid format. Expected: $description" }
            return 'Has an invalid format.'
        }
        default { return "Is not valid ($Keyword)." }
    }
}

function Get-ImportProfileSchemaError {
    # Schema layer: returns { Pointer; Message } for every schema violation.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.Text.Json.Nodes.JsonNode] $Node,
        [AllowNull()] $Instance
    )

    $loaded = Get-ImportProfileSchema
    $options = [Json.Schema.EvaluationOptions]::new()
    $options.OutputFormat = [Json.Schema.OutputFormat]::List
    $result = $loaded.Schema.Evaluate($Node, $options)
    if ($result.IsValid) { return }

    foreach ($detail in $result.Details) {
        if (-not $detail.HasErrors) { continue }
        $instancePointer = $detail.InstanceLocation.ToString()
        $schemaPointer = $detail.EvaluationPath.ToString()
        # A failing 'if' only selects the branch (the version gate); it is not an error.
        if ($schemaPointer -match '^/if(/|$)') { continue }
        foreach ($key in $detail.Errors.Keys) {
            $keyword = $key
            if (-not $keyword -and $schemaPointer -match '/additionalProperties$') { $keyword = 'additionalProperties' }

            if ($keyword -eq 'required') {
                # Report each missing key at its own pointer.
                $schemaNode = (Get-JsonPointerTarget $loaded.Document $schemaPointer).Value
                $present = (Get-JsonPointerTarget $Instance $instancePointer).Value
                foreach ($name in $schemaNode['required']) {
                    if ($present -is [System.Collections.IDictionary] -and $present.Contains($name)) { continue }
                    [pscustomobject]@{
                        Pointer = "$instancePointer/$(ConvertTo-JsonPointerSegment $name)"
                        Message = 'Required key is missing.'
                    }
                }
                continue
            }

            $schemaNode = if ($keyword -eq 'additionalProperties') { $null } else {
                (Get-JsonPointerTarget $loaded.Document $schemaPointer).Value
            }
            [pscustomobject]@{
                Pointer = $instancePointer
                Message = Format-ImportProfileSchemaMessage -Keyword $keyword -InstancePointer $instancePointer -SchemaNode $schemaNode
            }
        }
    }
}

function Get-ImportProfileRuleError {
    # Rule layer: secret-like keys, dryRun/execute, schemaVersion, connection
    # (version and sign-in method), culture, date formats.
    [CmdletBinding()]
    param([AllowNull()] $Instance)

    if ($Instance -isnot [System.Collections.IDictionary]) { return }

    $supported = $script:SupportedProfileSchemaVersion -join ', '
    $version = $Instance['schemaVersion']
    $isSupported = $Instance.Contains('schemaVersion') -and
        ($version -is [int] -or $version -is [long] -or $version -is [double] -or $version -is [decimal]) -and
        ($script:SupportedProfileSchemaVersion -contains $version)
    if (-not $isSupported) {
        $what = if ($Instance.Contains('schemaVersion')) { 'Unsupported' } else { 'Missing' }
        [pscustomobject]@{
            Pointer = '/schemaVersion'
            Message = "$what schemaVersion. Supported versions: $supported."
        }
    }

    # Walk every key; mapping and options.lookupKeyFields keys are user data.
    $pending = [System.Collections.Generic.Stack[object]]::new()
    $pending.Push(@{ Node = $Instance; Pointer = '' })
    while ($pending.Count -gt 0) {
        $item = $pending.Pop()
        $node = $item.Node
        $pointer = $item.Pointer
        if ($node -is [System.Collections.IDictionary]) {
            $isMapping = $pointer -eq '/mapping'
            $isUserData = $isMapping -or $pointer -eq '/options/lookupKeyFields'
            foreach ($key in @($node.Keys)) {
                $childPointer = "$pointer/$(ConvertTo-JsonPointerSegment $key)"
                $normalized = $key -replace '[^A-Za-z0-9]', ''
                if (-not $isMapping -and $normalized -in 'dryRun', 'execute') {
                    [pscustomobject]@{
                        Pointer = $childPointer
                        Message = 'A profile cannot switch the dry run on or off. Every import is a dry run ' +
                            'unless Import-SPListData is called with -Execute. Remove this key.'
                    }
                } elseif (-not $isMapping -and $normalized -in 'includeUnknown', 'resumeFrom') {
                    [pscustomobject]@{
                        Pointer = $childPointer
                        Message = 'A profile cannot start or steer a resume. Use -ResumeFrom and -IncludeUnknown on ' +
                            'the command line; -IncludeUnknown states that you checked the list yourself. Remove this key.'
                    }
                } elseif (-not $isUserData -and $normalized -match $script:ProfileSecretKeyPattern -and
                    $childPointer -cnotin $script:ProfileSecretKeyExemption) {
                    [pscustomobject]@{
                        Pointer = $childPointer
                        Message = 'Secrets do not belong in a profile. Pass them on the command line (a certificate ' +
                            'password with -CertificatePassword as a secure string) or use -Connection. Non-secret sign-in ' +
                            'settings go in the connection object of a version 2 profile. Remove this key.'
                    }
                }
                if (-not $isUserData) { $pending.Push(@{ Node = $node[$key]; Pointer = $childPointer }) }
            }
        } elseif ($node -is [System.Collections.IList] -and $node -isnot [string]) {
            for ($i = 0; $i -lt $node.Count; $i++) {
                $pending.Push(@{ Node = $node[$i]; Pointer = "$pointer/$i" })
            }
        }
    }

    # The connection object needs version 2 and names at most one sign-in method.
    if ($Instance.Contains('connection')) {
        $connection = $Instance['connection']
        if ($isSupported -and $version -lt $script:ProfileConnectionSchemaVersion) {
            [pscustomobject]@{
                Pointer = '/connection'
                Message = "Connection settings need schemaVersion $script:ProfileConnectionSchemaVersion. " +
                    "Set `"schemaVersion`": $script:ProfileConnectionSchemaVersion, or remove this key."
            }
        } elseif ($connection -is [System.Collections.IDictionary]) {
            $methods = @($script:ProfileSignInMethodKey | Where-Object {
                    $connection.Contains($_) -and $null -ne $connection[$_] -and $connection[$_] -ne $false
                })
            if ($methods.Count -gt 1) {
                [pscustomobject]@{
                    Pointer = '/connection'
                    Message = "Only one sign-in method may be set, but the profile sets $($methods -join ' and '). " +
                        'Keep one of certificateThumbprint, certificatePath or deviceLogin.'
                }
            }
        }
    }

    $options = $Instance['options']
    if ($options -isnot [System.Collections.IDictionary]) { return }

    $culture = $options['culture']
    if ($culture -is [string] -and $culture -and $culture -ne 'invariant') {
        try {
            $null = [cultureinfo]::GetCultureInfo($culture, $true)
        } catch {
            [pscustomobject]@{
                Pointer = '/options/culture'
                Message = 'Unknown culture. Use invariant or a culture name such as de-DE.'
            }
        }
    }

    $dateFormats = $options['dateFormats']
    if ($dateFormats -is [System.Collections.IList]) {
        $sample = [datetime]::new(2000, 12, 31, 13, 45, 30)
        for ($i = 0; $i -lt $dateFormats.Count; $i++) {
            $format = $dateFormats[$i]
            if ($format -isnot [string] -or -not $format) { continue }  # schema layer reports these
            try {
                $null = $sample.ToString($format, [cultureinfo]::InvariantCulture)
            } catch {
                [pscustomobject]@{
                    Pointer = "/options/dateFormats/$i"
                    Message = 'Not a valid .NET date format string (for example dd.MM.yyyy).'
                }
            }
        }
    }
}

function Test-ImportProfileContent {
    <#
    .SYNOPSIS
        Validates profile JSON text. Returns all errors as { Pointer; Message },
        sorted by pointer; nothing when the profile is valid.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Json)

    try {
        $node = [System.Text.Json.Nodes.JsonNode]::Parse($Json)
        if ($null -eq $node) {
            return [pscustomobject]@{ Pointer = ''; Message = 'The profile must contain a JSON object at its root.' }
        }
        $instance = $Json | ConvertFrom-Json -AsHashtable -NoEnumerate -ErrorAction Stop
    } catch {
        $jsonError = $_.Exception
        while ($jsonError -and $jsonError -isnot [System.Text.Json.JsonException]) { $jsonError = $jsonError.InnerException }
        $where = if ($jsonError -and $null -ne $jsonError.LineNumber) {
            " (line $($jsonError.LineNumber + 1), position $($jsonError.BytePositionInLine + 1))"
        } else { '' }
        return [pscustomobject]@{ Pointer = ''; Message = "The profile is not valid JSON$where." }
    }

    $merged = [ordered]@{}
    foreach ($schemaError in @(Get-ImportProfileSchemaError -Node $node -Instance $instance)) {
        if (-not $merged.Contains($schemaError.Pointer)) { $merged[$schemaError.Pointer] = $schemaError }
    }
    foreach ($ruleError in @(Get-ImportProfileRuleError -Instance $instance)) {
        $merged[$ruleError.Pointer] = $ruleError
    }
    $merged.Values | Sort-Object -Property Pointer -CaseSensitive
}

function Read-ImportProfileText {
    # Reads the file as strict UTF-8 (BOM allowed). Returns $null for invalid bytes.
    param([string] $LiteralPath)

    try {
        [System.IO.File]::ReadAllText($LiteralPath, [System.Text.UTF8Encoding]::new($false, $true))
    } catch [System.Text.DecoderFallbackException] {
        $null
    }
}

function Test-ImportProfile {
    <#
    .SYNOPSIS
        Validates a profile file. Returns all errors as { Pointer; Message }.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path)

    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $text = Read-ImportProfileText -LiteralPath $resolved
    if ($null -eq $text) {
        return [pscustomobject]@{ Pointer = ''; Message = 'The profile is not valid UTF-8.' }
    }
    Test-ImportProfileContent -Json $text
}

function Format-ImportProfileError {
    # One line per error: "/options/batchSize: Must be at least 1."
    param([object[]] $ProfileError)

    ($ProfileError | ForEach-Object {
            $where = if ($_.Pointer) { $_.Pointer } else { '(root)' }
            "  ${where}: $($_.Message)"
        }) -join [Environment]::NewLine
}

function Read-ImportProfile {
    <#
    .SYNOPSIS
        Loads and validates an import profile. Throws ProfileNotFound or
        ProfileInvalid (with every error); returns the profile as a hashtable
        with a relative source.path and connection.certificatePath resolved
        against the profile directory.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        throw (New-ImportError -Name 'ProfileNotFound' -Category ObjectNotFound -TargetObject $Path `
                -Message "The import profile '$Path' was not found.")
    }

    $text = Read-ImportProfileText -LiteralPath $resolved
    $profileErrors = @(if ($null -eq $text) {
            [pscustomobject]@{ Pointer = ''; Message = 'The profile is not valid UTF-8.' }
        } else {
            Test-ImportProfileContent -Json $text
        })
    if ($profileErrors.Count -gt 0) {
        $noun = if ($profileErrors.Count -eq 1) { 'error' } else { 'errors' }
        $record = New-ImportError -Name 'ProfileInvalid' -Category InvalidData -TargetObject $Path `
            -Message ("The import profile '$Path' is invalid ($($profileErrors.Count) $noun):" +
            [Environment]::NewLine + (Format-ImportProfileError $profileErrors))
        $record.Exception.Data['ProfileErrors'] = $profileErrors
        throw $record
    }

    $importProfile = $text | ConvertFrom-Json -AsHashtable

    # Relative file paths are resolved against the profile's directory (design D6;
    # add-profile-connection-settings D3).
    $profileDirectory = Split-Path -Parent $resolved
    foreach ($entry in @(@('source', 'path'), @('connection', 'certificatePath'))) {
        $section = $importProfile[$entry[0]]
        $key = $entry[1]
        if ($section -is [System.Collections.IDictionary] -and $section[$key] -is [string] -and
            -not [System.IO.Path]::IsPathRooted($section[$key])) {
            $section[$key] = [System.IO.Path]::GetFullPath((Join-Path $profileDirectory $section[$key]))
        }
    }

    $importProfile
}
