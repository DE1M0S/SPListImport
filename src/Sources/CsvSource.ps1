# CSV and TSV source adapters (tabular-sources; change add-tabular-source-adapters).
#
# Parsing: a small quote-aware parser fed line by line from a strict
# StreamReader (design D2, as amended): quoted fields may contain the
# delimiter, line breaks and doubled quotes. Every record knows the physical
# line it starts on, including after blank lines and multi-line fields.
# Values are always delivered as strings (no type inference).

function Resolve-DelimitedDelimiter {
    # Normalizes the delimiter option: one character, or 'tab' / '\t'.
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [AllowEmptyString()] [string] $Delimiter)

    if (-not $Delimiter) { return $null }
    if ($Delimiter -in 'tab', '\t') { return "`t" }
    if ($Delimiter.Length -ne 1 -or $Delimiter -in '"', "`r", "`n") {
        throw (New-ImportError -Name 'DelimiterInvalid' -Category InvalidArgument -TargetObject $Delimiter `
                -Message "The delimiter must be a single character other than a quote or line break (or 'tab').")
    }
    $Delimiter
}

function Get-DelimitedEncoding {
    # Returns $null for the default (BOM, else strict UTF-8) or the named encoding.
    [CmdletBinding()]
    param([AllowNull()] [AllowEmptyString()] [string] $Name)

    if (-not $Name) { return $null }
    if ($Name -in 'utf-8', 'utf8') { return [System.Text.UTF8Encoding]::new($false, $true) }
    try {
        [System.Text.Encoding]::GetEncoding($Name)
    } catch {
        throw (New-ImportError -Name 'EncodingNotSupported' -Category InvalidArgument -TargetObject $Name `
                -Message "The encoding '$Name' is not supported. Use a name such as utf-8, windows-1252 or utf-16.")
    }
}

function Test-DelimitedLineEmpty {
    # True if a raw line has no content besides delimiters, quotes and white space.
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyString()] [string] $Line)

    $Line -match '^[\s,;|"]*$'
}

function Get-CsvDelimiterFromHeader {
    # Comma or semicolon, whichever occurs outside quotes in the header line (design D3).
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Line,
        [Parameter(Mandatory)] [string] $Source
    )

    $outside = [regex]::Replace($Line, '"[^"]*"', '')
    $hasComma = $outside.Contains(',')
    $hasSemicolon = $outside.Contains(';')
    if ($hasComma -and $hasSemicolon) {
        throw (New-ImportError -Name 'DelimiterAmbiguous' -Category InvalidData -TargetObject $Source `
                -Message "The header line of '$Source' contains both commas and semicolons. Set the delimiter option (-Delimiter ',' or -Delimiter ';').")
    }
    if ($hasSemicolon) { return ';' }
    ','
}

function Assert-TextFileTabDelimited {
    # Guard for .txt files read as TSV because of their extension (change
    # add-txt-as-tsv-default, design D2): a header line without a tab but with
    # a comma or semicolon outside quotes is most likely CSV, so fail instead
    # of reading each line as one column.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Line,
        [Parameter(Mandatory)] [string] $Source
    )

    $outside = [regex]::Replace($Line, '"[^"]*"', '')
    if ($outside.Contains("`t")) { return }
    if ($outside.Contains(',') -or $outside.Contains(';')) {
        throw (New-ImportError -Name 'TextFileNotTabDelimited' -Category InvalidData -TargetObject $Source `
                -Message ("The header line of '$Source' contains no tab but commas or semicolons, so the file does not " +
                    "look tab-delimited. Use -Format csv for comma- or semicolon-delimited text, -Delimiter to name the " +
                    "delimiter, or -Format tsv to read it as tab-delimited anyway."))
    }
}

function Read-DelimitedRecordLine {
    <#
    .SYNOPSIS
        Reads physical lines and emits parsed records:
        @{ StartLine; Values = string[]; Unterminated = bool }.
        The delimiter is resolved by -GetDelimiter on the first non-empty line.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [System.IO.TextReader] $Reader,
        [Parameter(Mandatory)] [scriptblock] $GetDelimiter,
        [Parameter(Mandatory)] [string] $Source
    )

    $delimiter = $null
    $lineNumber = 0
    $values = [System.Collections.Generic.List[string]]::new()
    $field = [System.Text.StringBuilder]::new()
    $inQuotes = $false
    $startLine = 0

    while ($true) {
        try {
            $line = $Reader.ReadLine()
        } catch [System.Text.DecoderFallbackException] {
            throw (New-ImportError -Name 'SourceEncodingInvalid' -Category InvalidData -TargetObject $Source `
                    -InnerException $_.Exception `
                    -Message "'$Source' is not valid UTF-8 (near line $($lineNumber + 1)). Set the encoding option, for example -Encoding windows-1252.")
        }
        if ($null -eq $line) { break }
        $lineNumber++
        if ($lineNumber -eq 1) { $line = $line.TrimStart([char] 0xFEFF) }

        if (-not $inQuotes) {
            $startLine = $lineNumber
            if ($null -eq $delimiter) {
                if (Test-DelimitedLineEmpty -Line $line) {
                    [pscustomobject]@{ StartLine = $lineNumber; Values = [string[]]@($line); Unterminated = $false }
                    continue
                }
                $delimiter = [char] (& $GetDelimiter $line)
            }
            # Fast path: no quotes at all.
            if ($line.IndexOf([char] '"') -lt 0) {
                [pscustomobject]@{ StartLine = $lineNumber; Values = $line.Split($delimiter); Unterminated = $false }
                continue
            }
        }

        $i = 0
        $length = $line.Length
        while ($i -lt $length) {
            $ch = $line[$i]
            if ($inQuotes) {
                if ($ch -eq [char] '"') {
                    if ($i + 1 -lt $length -and $line[$i + 1] -eq [char] '"') {
                        [void] $field.Append([char] '"')
                        $i += 2
                        continue
                    }
                    $inQuotes = $false
                    $i++
                    continue
                }
                [void] $field.Append($ch)
                $i++
                continue
            }
            if ($ch -eq [char] '"' -and $field.Length -eq 0) {
                $inQuotes = $true
                $i++
                continue
            }
            if ($ch -eq $delimiter) {
                $values.Add($field.ToString())
                [void] $field.Clear()
                $i++
                continue
            }
            [void] $field.Append($ch)
            $i++
        }

        if ($inQuotes) {
            [void] $field.Append("`n")
            continue
        }

        $values.Add($field.ToString())
        [pscustomobject]@{ StartLine = $startLine; Values = $values.ToArray(); Unterminated = $false }
        $values.Clear()
        [void] $field.Clear()
    }

    if ($inQuotes) {
        $values.Add($field.ToString().TrimEnd("`n"))
        [pscustomobject]@{ StartLine = $startLine; Values = $values.ToArray(); Unterminated = $true }
    }
}

function Read-DelimitedFile {
    <#
    .SYNOPSIS
        Shared CSV/TSV implementation. With -HeaderOnly it returns the source
        info; otherwise it emits one record per data row (empty rows between
        data rows included, trailing empty rows not).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [System.Collections.IDictionary] $Options = @{},
        # "auto" (comma/semicolon detection) or a delimiter character.
        [Parameter(Mandatory)] [string] $DefaultDelimiter,
        [switch] $HeaderOnly
    )

    $source = Split-Path -Leaf $Path
    $fallbackDelimiter = $DefaultDelimiter
    $headerRow = if ($Options['headerRow']) { [int] $Options['headerRow'] } else { 0 }
    $delimiterOption = Resolve-DelimitedDelimiter -Delimiter $Options['delimiter']
    $encoding = Get-DelimitedEncoding -Name $Options['encoding']

    # A .txt file is TSV only by default; without -Format and -Delimiter its
    # header line is checked (Assert-TextFileTabDelimited).
    $guardTextFile = -not $delimiterOption -and -not $Options['format'] -and
        [System.IO.Path]::GetExtension($Path) -ieq '.txt'

    $script:DelimitedChosenDelimiter = $null
    $getDelimiter = {
        param($headerLine)
        if ($guardTextFile) { Assert-TextFileTabDelimited -Line $headerLine -Source $source }
        $chosen = if ($delimiterOption) { $delimiterOption }
        elseif ($fallbackDelimiter -eq 'auto') { Get-CsvDelimiterFromHeader -Line $headerLine -Source $source }
        else { $fallbackDelimiter }
        $script:DelimitedChosenDelimiter = $chosen
        $chosen
    }
    if ($headerRow) {
        # The delimiter is detected from the header line, not from title lines above it.
        $headerLine = $null
        $probeStream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            $probe = if ($encoding) { [System.IO.StreamReader]::new($probeStream, $encoding, $false) }
            else { [System.IO.StreamReader]::new($probeStream, [System.Text.UTF8Encoding]::new($false, $true), $true) }
            for ($n = 1; $n -le $headerRow; $n++) {
                try { $headerLine = $probe.ReadLine() } catch [System.Text.DecoderFallbackException] { $headerLine = $null; break }
                if ($null -eq $headerLine) { break }
            }
        } finally {
            $probeStream.Dispose()
        }
        if ($null -eq $headerLine -or (Test-DelimitedLineEmpty -Line $headerLine)) {
            throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRow -Unit 'line')
        }
        $fixed = & $getDelimiter $headerLine.TrimStart([char] 0xFEFF)
        $getDelimiter = { param($headerLine) $null = $headerLine; $fixed }.GetNewClosure()
    }

    $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $reader = if ($encoding) { [System.IO.StreamReader]::new($stream, $encoding, $false) }
        else { [System.IO.StreamReader]::new($stream, [System.Text.UTF8Encoding]::new($false, $true), $true) }

        $layout = $null
        $pendingEmpty = [System.Collections.Generic.List[object]]::new()
        $columnLabel = { param($index) "$($index + 1)" }

        foreach ($row in Read-DelimitedRecordLine -Reader $reader -GetDelimiter $getDelimiter -Source $source) {
            if ($null -eq $layout) {
                $isHeader = if ($headerRow) { $row.StartLine -eq $headerRow } else { -not (Test-TabularRowEmpty -Cell $row.Values) }
                if (-not $isHeader) {
                    if ($headerRow -and $row.StartLine -gt $headerRow) {
                        throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRow -Unit 'line')
                    }
                    continue
                }
                if (Test-TabularRowEmpty -Cell $row.Values) {
                    throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRow -Unit 'line')
                }
                $layout = Get-TabularFieldLayout -HeaderCell $row.Values -Source $source
                if ($HeaderOnly) {
                    return [pscustomobject]@{
                        FieldNames = [string[]] @($layout.Fields.Name)
                        Details    = [ordered]@{
                            delimiter  = $script:DelimitedChosenDelimiter
                            encoding   = $reader.CurrentEncoding.WebName
                            headerLine = $row.StartLine
                        }
                    }
                }
                continue
            }

            $display = "$source, line $($row.StartLine)"
            $record = New-SourceRecord -Source $source -Display $display -Parts ([ordered]@{ line = $row.StartLine })
            $values = $row.Values

            if (Test-TabularRowEmpty -Cell $values) {
                foreach ($field in $layout.Fields) { $record.Fields[$field.Name] = $null }
                $pendingEmpty.Add($record)
                continue
            }

            Assert-TabularEmptyHeaderColumn -Layout $layout -Cell $values -Source $source -ColumnLabel $columnLabel -Position "line $($row.StartLine)"
            foreach ($field in $layout.Fields) {
                $raw = if ($field.Index -lt $values.Count) { $values[$field.Index] } else { $null }
                Set-SourceRecordField -Record $record -Name $field.Name -RawValue $raw
            }
            if ($values.Count -gt $layout.ColumnCount) {
                Add-SourceRecordIssue -Record $record -Code 'read-extra-values' `
                    -Message "Expected $($layout.ColumnCount) values but found $($values.Count)."
            }
            if ($row.Unterminated) {
                Add-SourceRecordIssue -Record $record -Code 'read-unterminated-quote' `
                    -Message 'A quoted value is not closed before the end of the file.'
            }

            # Empty rows count only between data rows, not after the last one.
            foreach ($empty in $pendingEmpty) { $empty }
            $pendingEmpty.Clear()
            $record
        }

        if ($null -eq $layout) {
            throw (New-TabularHeaderNotFoundError -Source $source -HeaderRow $headerRow -Unit 'line')
        }
    } finally {
        $stream.Dispose()
    }
}

function Get-CsvSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-DelimitedFile -Path $Path -Options $Options -DefaultDelimiter 'auto' -HeaderOnly
}

function Read-CsvSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-DelimitedFile -Path $Path -Options $Options -DefaultDelimiter 'auto'
}

function Get-TsvSourceInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-DelimitedFile -Path $Path -Options $Options -DefaultDelimiter "`t" -HeaderOnly
}

function Read-TsvSource {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Path, [System.Collections.IDictionary] $Options = @{})
    Read-DelimitedFile -Path $Path -Options $Options -DefaultDelimiter "`t"
}
