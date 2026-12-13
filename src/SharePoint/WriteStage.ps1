# Write stage (import-execution, item-update): writes one list item per Valid
# record, as validation planned it (Action). Only called by the engine when
# -Execute was given and confirmed.
#
# - Create records: Add-PnPListItem. Update records (writeMode update or
#   upsert only): Set-PnPListItem -UpdateType Update with the changed fields
#   only. Remove-PnPListItem is never used, and Unchanged records are never
#   written.
# - Records are written in source order, in chunks of options.batchSize
#   (1-1000, default 100): one PnP batch per chunk (New-PnPBatch,
#   Add-PnPListItem -Batch, Invoke-PnPBatch -Details). batchSize 1 writes
#   item by item without -Batch, which gives exact outcomes (design D2).
# - Every attempted record ends Created (with ItemId), Updated, Failed (with
#   the error) or Unknown (design D3). Unknown records are never retried.
# - continueOnError = false stops after the first chunk with a Failed or
#   Unknown record; records not attempted stay Valid (design D5).

$script:WriteBatchSizeRange = @(1, 1000)

function ConvertTo-ImportItemValue {
    # Add-PnPListItem -Values takes a Hashtable.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([AllowNull()] [System.Collections.IDictionary] $Values)
    $table = @{}
    if ($Values) { foreach ($key in $Values.Keys) { $table[$key] = $Values[$key] } }
    $table
}

function Get-ImportUpdateValue {
    # The values an update sends: the changed fields only (item-update D4/D5),
    # taken from Values, where pending users were resolved before writing.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param([Parameter(Mandatory)] $Record)
    $table = @{}
    foreach ($change in @($Record.Changes)) {
        if ($null -eq $change) { continue }
        $table[$change.Field] = if ($Record.Values.Contains($change.Field)) { $Record.Values[$change.Field] } else { $change.New }
    }
    $table
}

function Get-ImportJsonProperty {
    # A property of a JSON object, by exact name, or $null. SharePoint's item
    # responses contain both "Id" and "ID", which ConvertFrom-Json rejects as
    # duplicate keys, so System.Text.Json is used.
    param([System.Text.Json.JsonElement] $Element, [string[]] $Path)
    $current = $Element
    foreach ($name in $Path) {
        if ($current.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { return $null }
        $next = [System.Text.Json.JsonElement]::new()
        if (-not $current.TryGetProperty($name, [ref] $next)) { return $null }
        $current = $next
    }
    , $current
}

function Get-ImportBatchItemId {
    # The new item's ID from a batch request's ResponseJson, or $null.
    [CmdletBinding()]
    param([AllowNull()] [string] $ResponseJson)
    if (-not $ResponseJson) { return $null }
    try { $document = [System.Text.Json.JsonDocument]::Parse($ResponseJson) } catch { return $null }
    try {
        foreach ($path in @('Id'), @('ID'), @('d', 'Id'), @('d', 'ID')) {
            $element = Get-ImportJsonProperty -Element $document.RootElement -Path $path
            $id = 0
            if ($null -ne $element -and $element.ValueKind -eq [System.Text.Json.JsonValueKind]::Number -and
                $element.TryGetInt32([ref] $id) -and $id -gt 0) { return $id }
        }
        $null
    } finally {
        $document.Dispose()
    }
}

function Get-ImportBatchErrorText {
    # The server's error message from a failed request's ResponseJson, or $null.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [string] $ResponseJson)
    if (-not $ResponseJson) { return $null }
    try { $document = [System.Text.Json.JsonDocument]::Parse($ResponseJson) } catch { return $null }
    try {
        foreach ($path in @('odata.error', 'message', 'value'), @('error', 'message', 'value'), @('error', 'message')) {
            $element = Get-ImportJsonProperty -Element $document.RootElement -Path $path
            if ($null -ne $element -and $element.ValueKind -eq [System.Text.Json.JsonValueKind]::String) { return $element.GetString() }
        }
        $null
    } finally {
        $document.Dispose()
    }
}

function Test-ImportTransportError {
    # True when an exception means the request may or may not have reached
    # SharePoint (connection lost, timeout): the outcome is unknown.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [System.Exception] $Exception)
    $current = $Exception
    while ($current) {
        if ($current -is [System.IO.IOException] -or $current -is [System.Net.Sockets.SocketException] -or
            $current -is [System.TimeoutException] -or $current -is [System.Threading.Tasks.TaskCanceledException]) { return $true }
        if ($current -is [System.Net.Http.HttpRequestException] -and $null -eq $current.StatusCode) { return $true }
        $current = $current.InnerException
    }
    $false
}

function Set-ImportRecordOutcome {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Changes an in-memory record only.')]
    param(
        [Parameter(Mandatory)] $Record,
        [Parameter(Mandatory)] [ValidateSet('Created', 'Updated', 'Failed', 'Unknown')] [string] $Status,
        [AllowNull()] $ItemId,
        [string] $Message
    )
    $Record.Status = $Status
    $isUpdate = (Get-ObjectPropertyValue $Record 'Action') -eq 'Update'
    switch ($Status) {
        'Created' { $Record.ItemId = [int] $ItemId }
        'Updated' { }   # the item ID is known from validation
        'Failed' {
            $what = if ($isUpdate) { "update item $($Record.ItemId)" } else { 'create the item' }
            Add-SourceRecordIssue -Record $Record -Severity Error -Code 'write-failed' `
                -Message "SharePoint did not $($what): $Message"
        }
        'Unknown' {
            $what = if ($isUpdate) { "item $($Record.ItemId) was updated" } else { 'the item was created' }
            Add-SourceRecordIssue -Record $Record -Severity Warning -Code 'write-outcome-unknown' `
                -Message "It is not known whether $what ($Message). Check the list before re-importing this record."
        }
    }
}

function Resolve-ImportBatchOutcome {
    <#
    .SYNOPSIS
        Maps the output of Invoke-PnPBatch -Details to per-record outcomes
        (design D3). The details come in queue order, one per request; the
        BatchResult error objects come in the order of the failed requests.
        A request that succeeded but whose item ID cannot be read, and every
        record of a batch whose details do not line up, become Unknown.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object[]] $Records,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Output
    )
    $details = @($Output | Where-Object { $null -ne $_ -and $_.PSObject.Properties['HttpStatusCode'] })
    $errors = @($Output | Where-Object { $null -ne $_ -and $_.PSObject.Properties['ErrorMessage'] })

    if ($details.Count -ne $Records.Count) {
        foreach ($record in $Records) {
            Set-ImportRecordOutcome -Record $record -Status Unknown `
                -Message "SharePoint returned $($details.Count) result(s) for $($Records.Count) request(s)"
        }
        return
    }

    $errorIndex = 0
    for ($i = 0; $i -lt $Records.Count; $i++) {
        $code = [int] $details[$i].HttpStatusCode
        if ($code -ge 200 -and $code -lt 300 -and $Records[$i].Action -eq 'Update') {
            Set-ImportRecordOutcome -Record $Records[$i] -Status Updated
        } elseif ($code -ge 200 -and $code -lt 300) {
            $id = Get-ImportBatchItemId -ResponseJson $details[$i].ResponseJson
            if ($id) { Set-ImportRecordOutcome -Record $Records[$i] -Status Created -ItemId $id }
            else { Set-ImportRecordOutcome -Record $Records[$i] -Status Unknown -Message 'SharePoint reported success without an item ID' }
        } elseif ($code -ge 400) {
            $text = Get-ImportBatchErrorText -ResponseJson $details[$i].ResponseJson
            if ($errorIndex -lt $errors.Count) {
                if (-not $text) { $text = $errors[$errorIndex].ErrorMessage }
                $errorIndex++
            }
            if (-not $text) { $text = "HTTP status $code" }
            Set-ImportRecordOutcome -Record $Records[$i] -Status Failed -Message $text
        } else {
            Set-ImportRecordOutcome -Record $Records[$i] -Status Unknown -Message 'the request was not executed or has no status'
        }
    }
}

function Write-ImportRecordChunk {
    # Writes one chunk of Valid records and sets their outcomes.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object[]] $Records,
        [Parameter(Mandatory)] $ListId,
        [Parameter(Mandatory)] [int] $BatchSize,
        [AllowNull()] $Connection
    )
    $connection = if ($Connection) { @{ Connection = $Connection } } else { @{} }

    if ($BatchSize -eq 1) {
        foreach ($record in $Records) {
            if ($record.Action -eq 'Update') {
                try {
                    $null = Set-PnPListItem -List $ListId -Identity $record.ItemId -Values (Get-ImportUpdateValue $record) -UpdateType Update @connection -ErrorAction Stop
                    Set-ImportRecordOutcome -Record $record -Status Updated
                } catch {
                    $status = if (Test-ImportTransportError -Exception $_.Exception) { 'Unknown' } else { 'Failed' }
                    Set-ImportRecordOutcome -Record $record -Status $status -Message $_.Exception.Message
                }
                continue
            }
            try {
                $item = Add-PnPListItem -List $ListId -Values (ConvertTo-ImportItemValue $record.Values) @connection -ErrorAction Stop
                $id = Get-ImportLoadedValue $item 'Id'
                if ($id) { Set-ImportRecordOutcome -Record $record -Status Created -ItemId $id }
                else { Set-ImportRecordOutcome -Record $record -Status Unknown -Message 'SharePoint returned no item ID' }
            } catch {
                $status = if (Test-ImportTransportError -Exception $_.Exception) { 'Unknown' } else { 'Failed' }
                Set-ImportRecordOutcome -Record $record -Status $status -Message $_.Exception.Message
            }
        }
        return
    }

    try {
        $batch = New-PnPBatch @connection -ErrorAction Stop
        foreach ($record in $Records) {
            if ($record.Action -eq 'Update') {
                Set-PnPListItem -List $ListId -Identity $record.ItemId -Values (Get-ImportUpdateValue $record) -UpdateType Update -Batch $batch @connection -ErrorAction Stop | Out-Null
            } else {
                Add-PnPListItem -List $ListId -Values (ConvertTo-ImportItemValue $record.Values) -Batch $batch @connection -ErrorAction Stop | Out-Null
            }
        }
    } catch {
        # Nothing was sent yet: queueing happens locally.
        foreach ($record in $Records) { Set-ImportRecordOutcome -Record $record -Status Failed -Message $_.Exception.Message }
        return
    }

    try {
        $output = @(Invoke-PnPBatch -Batch $batch -Details @connection -ErrorAction Stop)
    } catch {
        foreach ($record in $Records) {
            Set-ImportRecordOutcome -Record $record -Status Unknown -Message "the batch was interrupted: $($_.Exception.Message)"
        }
        return
    }
    Resolve-ImportBatchOutcome -Records $Records -Output $output
}

function Write-ImportRecord {
    <#
    .SYNOPSIS
        Stage 6: creates or updates one list item per Valid record, as
        validation planned it, in chunks of batchSize, and sets
        Created/Updated/Failed/Unknown (import-execution, item-update).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Context
    )

    if ($Context.IsDryRun) { return }
    $options = $Context.Options
    $batchSize = [int] $options.options.batchSize
    if ($batchSize -lt $script:WriteBatchSizeRange[0] -or $batchSize -gt $script:WriteBatchSizeRange[1]) {
        throw (New-ImportError -Name 'BatchSizeInvalid' -Category InvalidArgument -TargetObject $batchSize `
                -Message "batchSize must be from $($script:WriteBatchSizeRange[0]) to $($script:WriteBatchSizeRange[1]); it is $batchSize.")
    }

    $valid = @($Context.Records | Where-Object Status -EQ 'Valid')
    $listId = $Context.Schema.List.Id
    $chunkCount = [Math]::Ceiling($valid.Count / $batchSize)
    $stopped = $false
    for ($chunk = 0; $chunk -lt $chunkCount; $chunk++) {
        $records = @($valid[($chunk * $batchSize)..([Math]::Min(($chunk + 1) * $batchSize, $valid.Count) - 1)])
        Write-Progress -Activity 'Writing list items' -Status "Batch $($chunk + 1) of $chunkCount" -PercentComplete ([int] (100 * $chunk / $chunkCount))
        Write-ImportRecordChunk -Records $records -ListId $listId -BatchSize $batchSize -Connection $Context.Connection
        Add-ImportJournalOutcome -Context $Context -Records $records

        $problems = @($records | Where-Object { $_.Status -in 'Failed', 'Unknown' })
        if ($problems.Count -gt 0 -and -not $options.options.continueOnError) {
            $remaining = $valid.Count - ($chunk + 1) * $batchSize
            if ($remaining -gt 0) {
                Write-Warning ("Writing stopped after batch $($chunk + 1) of $chunkCount because it had failed or unknown records " +
                    "and continueOnError is false. $remaining valid record(s) were not attempted and stay Valid.")
            }
            $stopped = $true
            break
        }
    }
    Write-Progress -Activity 'Writing list items' -Completed

    $created = @($valid | Where-Object Status -EQ 'Created').Count
    $updated = @($valid | Where-Object Status -EQ 'Updated').Count
    $failed = @($valid | Where-Object Status -EQ 'Failed').Count
    $unknown = @($valid | Where-Object Status -EQ 'Unknown').Count
    $notAttempted = @($valid | Where-Object Status -EQ 'Valid').Count
    $summary = if ((Get-ImportWriteMode -Options $options) -eq 'insert') { "Created $created item(s); $failed failed; $unknown unknown." }
    else { "Created $created item(s); updated $updated; $failed failed; $unknown unknown." }
    if ($stopped -and $notAttempted -gt 0) { $summary += " $notAttempted not attempted." }
    Write-Information -MessageData $summary -Tags 'SPListImport', 'Write'
    if ($unknown -gt 0) {
        Write-Warning ("$unknown record(s) have an unknown outcome: their items may or may not exist. Check the list for them " +
            'before re-importing them; they were not retried.')
    }
}
