#Requires -Version 7.4
# The real minimum is 7.4.6, enforced by the module manifest this script imports;
# #Requires compares only major.minor, so it cannot express the patch level.
<#
.SYNOPSIS
    Local performance benchmark of the import pipeline (add-import-resume D6).

.DESCRIPTION
    Generates a source with -Count records and imports it with -Execute into
    a fake list. Every PnP cmdlet the importer calls is replaced by an
    in-process fake, so nothing reaches SharePoint or the network. Prints the
    time spent in each pipeline stage and the throughput.

    The numbers measure the importer's own work (reading, conversion,
    validation, building batches, reports). Real imports add SharePoint
    round trips and throttling, which no local benchmark can reproduce. The
    script is not part of Invoke-Checks, and no timing is a gate. Record the
    results, with the machine they ran on, in docs/SESSION_LOG.md.

.EXAMPLE
    pwsh ./build/Measure-Import.ps1
    pwsh ./build/Measure-Import.ps1 -Count 2000 -Format xlsx
    pwsh ./build/Measure-Import.ps1 -Format json -Nested

.PARAMETER Nested
    JSON only (implies -Format json): writes Budget, Start and Status below
    each record ("plan": { "Budget", "Start", "status": { "name" } }) and maps
    the path fields with -Mapping (add-nested-field-paths). Compare it with
    -Format json for the cost of the nested walk.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 1000000)]
    [int] $Count = 10000,

    [ValidateSet('csv', 'xlsx', 'json')]
    [string] $Format = 'csv',

    [switch] $Nested,

    [ValidateRange(1, 1000)]
    [int] $BatchSize = 100
)

$ErrorActionPreference = 'Stop'
if ($Nested) { $Format = 'json' }
$repoRoot = Split-Path -Parent $PSScriptRoot
$modulesPath = Join-Path $repoRoot '.modules'
if (($env:PSModulePath -split [IO.Path]::PathSeparator) -notcontains $modulesPath) {
    $env:PSModulePath = $modulesPath + [IO.Path]::PathSeparator + $env:PSModulePath
}
$savedWarningPreference = $WarningPreference
try {
    $WarningPreference = 'SilentlyContinue'   # ImportExcel: libgdiplus (autosize only)
    Import-Module ImportExcel -RequiredVersion 7.8.10
} finally {
    $WarningPreference = $savedWarningPreference
}
$module = Import-Module (Join-Path $repoRoot 'src/SPListImport.psd1') -Force -PassThru
# Builders for real PnP objects (connection, permissions, fields); no Pester needed.
Import-Module (Join-Path $repoRoot 'tests/Unit/TestHelpers/PnPMocks.psm1') -Force

$work = Join-Path ([System.IO.Path]::GetTempPath()) "splistimport-benchmark-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$null = New-Item -ItemType Directory -Path $work
try {
    # --- Source -------------------------------------------------------------
    $statuses = @('Planned', 'Active', 'Done')
    $generate = Measure-Command {
        $rows = foreach ($n in 1..$Count) {
            $budget = 1000 + ($n % 97) * 250.5
            $start = ([datetime] '2026-01-01').AddDays($n % 365).ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
            if ($Nested) {
                [ordered]@{ Title = "Project $n"; plan = [ordered]@{ Budget = $budget; Start = $start; status = [ordered]@{ name = $statuses[$n % 3] } } }
            } else {
                [pscustomobject][ordered]@{ Title = "Project $n"; Budget = $budget; Start = $start; Status = $statuses[$n % 3] }
            }
        }
        $source = Join-Path $work "projects.$Format"
        switch ($Format) {
            'csv' { $rows | Export-Csv -LiteralPath $source -NoTypeInformation -Encoding utf8NoBOM }
            'xlsx' { $rows | Export-Excel -Path $source -WorksheetName 'Projects' }
            'json' { ConvertTo-Json -InputObject @($rows) -Depth 5 -Compress | Set-Content -LiteralPath $source -Encoding utf8NoBOM }
        }
    }
    $source = Join-Path $work "projects.$Format"

    # --- Fake SharePoint ----------------------------------------------------
    $connection = New-PnPMockConnection -Url 'https://contoso.sharepoint.com/sites/Benchmark'
    $fake = @{
        List   = [pscustomobject]@{
            Title = 'Projects'; Id = [guid] '3c1e0a4e-6a1b-4c7e-9a52-0f1d2b3c4d5e'; BaseType = 'GenericList'; ItemCount = 0
            EffectiveBasePermissions = New-PnPMockPermission
        }
        Fields = @(
            New-PnPMockField -InternalName 'Title' -Type 'Text' -Required
            New-PnPMockField -InternalName 'Budget' -Type 'Number'
            New-PnPMockField -InternalName 'Start' -Type 'DateTime' -SchemaXml '<Field Type="DateTime" Name="Start" DisplayName="Start" Format="DateOnly" />'
            New-PnPMockField -InternalName 'Status' -Type 'Choice' -SchemaXml ('<Field Type="Choice" Name="Status" DisplayName="Status"><CHOICES>' +
                '<CHOICE>Planned</CHOICE><CHOICE>Active</CHOICE><CHOICE>Done</CHOICE></CHOICES></Field>')
        )
        Web    = [pscustomobject]@{
            Title            = 'Benchmark'
            RegionalSettings = [pscustomobject]@{ TimeZone = [pscustomobject]@{
                    Id = 4; Description = '(UTC+01:00) Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna'
                    Information = [pscustomobject]@{ Bias = -60 } } }
        }
    }
    $timings = [ordered]@{}
    & $module {
        param($Fake, $Timings)
        $script:BenchmarkFake = $Fake
        $script:BenchmarkQueue = 0
        $script:BenchmarkNextId = 0
        # Functions in the module scope take precedence over the PnP cmdlets.
        function script:Get-PnPConnection { throw 'The benchmark passes -Connection.' }
        function script:Connect-PnPOnline { throw 'The benchmark never signs in.' }
        function script:Get-PnPList { $script:BenchmarkFake.List }
        function script:Get-PnPField { $script:BenchmarkFake.Fields }
        function script:Get-PnPWeb { $script:BenchmarkFake.Web }
        function script:Get-PnPListItem { }
        function script:New-PnPBatch {
            $script:BenchmarkQueue = 0
            [System.Runtime.CompilerServices.RuntimeHelpers]::GetUninitializedObject([PnP.PowerShell.Commands.Model.PnPBatch])
        }
        function script:Add-PnPListItem {
            param($List, $Values, $Batch, $Connection)
            $null = $List, $Values, $Connection
            if ($Batch) { $script:BenchmarkQueue++; return }
            $script:BenchmarkNextId++
            [pscustomobject]@{ Id = $script:BenchmarkNextId }
        }
        function script:Invoke-PnPBatch {
            for ($i = 0; $i -lt $script:BenchmarkQueue; $i++) {
                $script:BenchmarkNextId++
                [pscustomobject]@{ HttpStatusCode = [System.Net.HttpStatusCode]::Created; ResponseJson = ('{{"Id":{0},"ID":{0}}}' -f $script:BenchmarkNextId) }
            }
        }
        # Time every stage of the engine (Core/ImportEngine.ps1).
        foreach ($name in 'Read-ImportSource', 'Connect-ImportTarget', 'Get-ImportTargetSchema', 'Invoke-ImportMapping',
            'ConvertTo-ImportValue', 'Test-ImportRecord', 'Start-ImportJournal', 'Write-ImportRecord',
            'Write-ImportFailedRecord', 'New-ImportRunOutput', 'Write-ImportReport') {
            $Timings[$name] = [timespan]::Zero
            $original = (Get-Command -Name $name -CommandType Function).ScriptBlock
            $stage = $name
            Set-Item -Path "function:script:$name" -Value ({
                    $watch = [System.Diagnostics.Stopwatch]::StartNew()
                    try { & $original @args } finally { $Timings[$stage] += $watch.Elapsed }
                }.GetNewClosure())
        }
    } $fake $timings

    # --- Run ----------------------------------------------------------------
    $mapping = if ($Nested) { @{ 'plan.Budget' = 'Budget'; 'plan.Start' = 'Start'; 'plan.status.name' = 'Status' } } else { @{} }
    $total = [System.Diagnostics.Stopwatch]::StartNew()
    $result = Import-SPListData -Path $source -Connection $connection -List 'Projects' -Execute -Confirm:$false `
        -BatchSize $BatchSize -Mapping $mapping -ReportDirectory (Join-Path $work 'reports') 6>$null
    $total.Stop()

    if ($result.Created -ne $Count) {
        throw "The benchmark run created $($result.Created) of $Count item(s) (Invalid $($result.Invalid), Failed $($result.Failed)); the fake list does not match the generated source."
    }

    # --- Output -------------------------------------------------------------
    $cpu = if ($IsLinux -and (Test-Path /proc/cpuinfo)) {
        ((Get-Content /proc/cpuinfo | Where-Object { $_ -like 'model name*' } | Select-Object -First 1) -replace '^model name\s*:\s*', '')
    } else { $env:PROCESSOR_IDENTIFIER }
    Write-Host ("SPListImport benchmark: {0} {1}{2} record(s), batch size {3}" -f $Count, $Format.ToUpperInvariant(), $(if ($Nested) { ' (nested)' } else { '' }), $BatchSize)
    Write-Host ("PowerShell {0} on {1}; {2} logical CPU(s){3}" -f $PSVersionTable.PSVersion, [System.Runtime.InteropServices.RuntimeInformation]::OSDescription,
        [Environment]::ProcessorCount, $(if ($cpu) { "; $cpu" } else { '' }))
    Write-Host ("Generating the source (not part of the run): {0:N1} s" -f $generate.TotalSeconds)
    $rowsOut = foreach ($name in $timings.Keys) {
        [pscustomobject]@{ Stage = $name; Seconds = [math]::Round($timings[$name].TotalSeconds, 2)
            'Share %' = [math]::Round(100 * $timings[$name].TotalSeconds / $total.Elapsed.TotalSeconds, 1) }
    }
    $rowsOut | Format-Table -AutoSize | Out-String | Write-Host
    Write-Host ("Total: {0:N1} s, {1:N0} records/s" -f $total.Elapsed.TotalSeconds, ($Count / $total.Elapsed.TotalSeconds))
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
