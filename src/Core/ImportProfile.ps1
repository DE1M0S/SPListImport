# Import profile loading.
#
# This is the minimal loader that the import command needs: the file must
# exist and contain a JSON object. Strict validation against
# schemas/import-profile.schema.json (unknown keys, secrets, dryRun,
# schemaVersion) is added by the change add-import-profiles.

function Read-ImportProfile {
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

    try {
        $json = Get-Content -LiteralPath $resolved -Raw -Encoding utf8
        $importProfile = $json | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    } catch {
        throw (New-ImportError -Name 'ProfileInvalid' -Category InvalidData -TargetObject $Path `
                -InnerException $_.Exception -Message "The import profile '$Path' is not valid JSON.")
    }

    if ($importProfile -isnot [System.Collections.IDictionary]) {
        throw (New-ImportError -Name 'ProfileInvalid' -Category InvalidData -TargetObject $Path `
                -Message "The import profile '$Path' must contain a JSON object at its root.")
    }

    # A relative source path is resolved against the profile's directory
    # (import-profiles: "Relative source paths").
    $source = $importProfile['source']
    if ($source -is [System.Collections.IDictionary] -and $source['path'] -is [string] -and
        -not [System.IO.Path]::IsPathRooted($source['path'])) {
        $profileDirectory = Split-Path -Parent $resolved
        $source['path'] = [System.IO.Path]::GetFullPath((Join-Path $profileDirectory $source['path']))
    }

    $importProfile
}
