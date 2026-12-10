# Report files (import-reporting, design D3/D4).
#
# Run ID: UTC start time + 4 random hex characters, e.g. 20261209T143012Z-7f3a.
# Every file of a run is named <runId>.<kind> in the report directory and is
# created with CreateNew, so an existing file is never overwritten. If the
# first file of a run already exists, the run gets a new random suffix;
# later collisions fail loudly.
#
# CSV dialect: UTF-8 with BOM, comma, RFC 4180 quoting, CRLF, header row.

function New-ImportRunId {
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Returns a string only.')]
    param([Parameter(Mandatory)] [datetime] $StartedUtc)
    $stamp = $StartedUtc.ToUniversalTime().ToString("yyyyMMdd'T'HHmmss'Z'", [cultureinfo]::InvariantCulture)
    "$stamp-$([System.Security.Cryptography.RandomNumberGenerator]::GetHexString(4, $true))"
}

function Get-ImportReportDirectory {
    # The report directory as a full path (default ./reports), created if missing.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [hashtable] $Context)
    $directory = Get-ObjectPropertyValue (Get-ObjectPropertyValue $Context.Options 'run') 'reportDirectory'
    if (-not $directory) { $directory = './reports' }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($directory)
    # Reports are written in every run, -WhatIf included (it is a dry run).
    $null = New-Item -ItemType Directory -Path $full -Force -WhatIf:$false -Confirm:$false
    $full
}

function Initialize-ImportRunIdentity {
    # Gives the context a run ID and start time if it has none yet.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes the in-memory run context only.')]
    param([Parameter(Mandatory)] [hashtable] $Context)
    if (-not $Context['RunStartedUtc']) { $Context.RunStartedUtc = [datetime]::UtcNow }
    if (-not $Context['RunId']) { $Context.RunId = New-ImportRunId -StartedUtc $Context.RunStartedUtc }
    if ($null -eq $Context['RunFiles']) { $Context.RunFiles = [System.Collections.Generic.List[string]]::new() }
}

function New-ImportFileExclusive {
    # Opens a new file for writing; returns $null if it already exists.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates a new report file; never overwrites.')]
    param([Parameter(Mandatory)] [string] $Path, [System.IO.FileShare] $Share = [System.IO.FileShare]::None)
    try {
        [System.IO.FileStream]::new($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, $Share)
    } catch [System.IO.IOException] {
        if (Test-Path -LiteralPath $Path) { return $null }
        throw
    }
}

function New-ImportRunFile {
    <#
    .SYNOPSIS
        Creates <runId>.<Kind> in the report directory, never overwriting.
        Returns { Path; Stream }. The caller disposes the stream.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates a new report file; never overwrites.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [string] $Kind,
        # Report of another run (a leftover journal): its run ID, never changed.
        [string] $RunId,
        [System.IO.FileShare] $Share = [System.IO.FileShare]::None
    )
    $directory = Get-ImportReportDirectory -Context $Context
    if ($RunId) {
        $path = Join-Path $directory "$RunId.$Kind"
        $stream = New-ImportFileExclusive -Path $path -Share $Share
        if (-not $stream) {
            throw (New-ImportError -Name 'ReportFileExists' -Category ResourceExists -TargetObject $path `
                    -Message "The report file '$path' already exists; it is never overwritten.")
        }
        return [pscustomobject]@{ Path = $path; Stream = $stream }
    }

    Initialize-ImportRunIdentity -Context $Context
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        $path = Join-Path $directory "$($Context.RunId).$Kind"
        $stream = New-ImportFileExclusive -Path $path -Share $Share
        if ($stream) {
            $Context.RunFiles.Add($path)
            return [pscustomobject]@{ Path = $path; Stream = $stream }
        }
        if ($Context.RunFiles.Count -gt 0) { break }
        # The first file of this run collides with another run: new suffix.
        $Context.RunId = New-ImportRunId -StartedUtc $Context.RunStartedUtc
    }
    throw (New-ImportError -Name 'ReportFileExists' -Category ResourceExists -TargetObject $path `
            -Message "The report file '$path' already exists; it is never overwritten.")
}

function Write-ImportFileText {
    # Writes text to a new run file and closes it; UTF-8, optionally with BOM.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $File, [Parameter(Mandatory)] [AllowEmptyString()] [string] $Text, [switch] $Bom)
    try {
        [byte[]] $bytes = [System.Text.UTF8Encoding]::new([bool] $Bom).GetPreamble() + [System.Text.Encoding]::UTF8.GetBytes($Text)
        $File.Stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $File.Stream.Dispose()
    }
}

function ConvertTo-ImportCsvText {
    # CSV text (CRLF, trailing newline) with a header row even without rows.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string[]] $Columns, [AllowEmptyCollection()] [object[]] $Rows = @())
    $lines = if ($Rows.Count -gt 0) {
        # Rows carry their properties in column order (no Select-Object: names are not wildcards).
        @($Rows | ConvertTo-Csv -NoTypeInformation -UseQuotes AsNeeded)
    } else {
        $empty = [ordered]@{}
        foreach ($column in $Columns) { $empty[$column] = '' }
        @([pscustomobject] $empty | ConvertTo-Csv -NoTypeInformation -UseQuotes AsNeeded)[0]
    }
    ($lines -join "`r`n") + "`r`n"
}

function Write-ImportCsvFile {
    # Writes a CSV run file (UTF-8 with BOM) and returns its path.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [hashtable] $Context,
        [Parameter(Mandatory)] [string] $Kind,
        [Parameter(Mandatory)] [string[]] $Columns,
        [AllowEmptyCollection()] [object[]] $Rows = @(),
        [string] $RunId
    )
    $file = New-ImportRunFile -Context $Context -Kind $Kind -RunId $RunId
    Write-ImportFileText -File $file -Text (ConvertTo-ImportCsvText -Columns $Columns -Rows $Rows) -Bom
    $file.Path
}
