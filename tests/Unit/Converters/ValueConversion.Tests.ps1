BeforeAll {
    . (Join-Path $PSScriptRoot '../TestHelpers/Initialize-TestEnvironment.ps1')

    function New-Field {
        param([string] $Type, [hashtable] $Property = @{})
        $field = @{ InternalName = "My$Type"; DisplayName = "My $Type"; Type = $Type }
        foreach ($key in $Property.Keys) { $field[$key] = $Property[$key] }
        [pscustomobject] $field
    }

    function New-Settings {
        param([string] $Culture = 'invariant', [string[]] $DateFormats = @(), [string] $Delimiter = ';', [string] $TimeZone = 'Europe/Berlin', [switch] $Export)
        & (Get-Module SPListImport) {
            param($C, $D, $M, $T, $E)
            New-ImportConversionSetting -Culture $C -DateFormats $D -MultiValueDelimiter $M -TimeZone ([TimeZoneInfo]::FindSystemTimeZoneById($T)) -SharePointExportValues $E
        } $Culture $DateFormats $Delimiter $TimeZone ([bool] $Export)
    }

    function Convert-Value {
        param([AllowNull()] $Value, $Field, $Settings = (New-Settings))
        & (Get-Module SPListImport) { param($V, $F, $S) ConvertTo-ImportFieldValue -Value $V -Field $F -Settings $S } $Value $Field $Settings
    }

    function Get-Code($Result) { @($Result.Issues | ForEach-Object Code) }
}

Describe 'Converter registry' {
    It 'resolves <Type> to <Command>' -ForEach @(
        @{ Type = 'Text'; Command = 'ConvertTo-TextFieldValue' }
        @{ Type = 'Note'; Command = 'ConvertTo-TextFieldValue' }
        @{ Type = 'Number'; Command = 'ConvertTo-NumberFieldValue' }
        @{ Type = 'Integer'; Command = 'ConvertTo-NumberFieldValue' }
        @{ Type = 'Currency'; Command = 'ConvertTo-NumberFieldValue' }
        @{ Type = 'Boolean'; Command = 'ConvertTo-BooleanFieldValue' }
        @{ Type = 'DateTime'; Command = 'ConvertTo-DateTimeFieldValue' }
        @{ Type = 'Choice'; Command = 'ConvertTo-ChoiceFieldValue' }
        @{ Type = 'MultiChoice'; Command = 'ConvertTo-ChoiceFieldValue' }
        @{ Type = 'URL'; Command = 'ConvertTo-UrlFieldValue' }
    ) {
        $entry = InModuleScope SPListImport -Parameters @{ T = $Type } { Get-ImportValueConverter -Type $T }
        $entry.Converter | Should -Be $Command
        $entry.RequiresConnection | Should -BeFalse
        InModuleScope SPListImport -Parameters @{ C = $Command } { Get-Command $C -ErrorAction Stop } | Should -Not -BeNullOrEmpty
    }

    It 'converts a Currency field with the Currency rules' {
        (Convert-Value '12,50 €' (New-Field Currency) (New-Settings -Culture 'de-DE')).Value | Should -Be 12.5
    }

    It 'reports a type without converter as unsupported, and never writes its value' {
        $result = Convert-Value '52.5,13.4' (New-Field Geolocation)
        $result.Value | Should -BeNullOrEmpty
        $result.Issues[0].Severity | Should -Be 'Error'
        $result.Issues[0].Code | Should -Be 'unsupported-field-type'
        $result.Issues[0].Field | Should -Be 'MyGeolocation'
        $result.Issues[0].Message | Should -BeLike '*Geolocation*not supported*'
        (InModuleScope SPListImport { Get-ImportValueConverter -Type 'Geolocation' }) | Should -BeNullOrEmpty
    }

    It 'uses a converter registered at runtime without engine changes' {
        InModuleScope SPListImport {
            Register-ImportValueConverter -Type 'Geolocation' -Converter {
                param($Value, $Field, $Settings)
                New-ImportConversionResult -Value "geo:$Value"
            }
        }
        try {
            (Convert-Value '52.5,13.4' (New-Field Geolocation)).Value | Should -Be 'geo:52.5,13.4'
        } finally {
            InModuleScope SPListImport { Unregister-ImportValueConverter -Type 'Geolocation' }
        }
    }

    It 'keeps the value apart from the message' {
        $result = Convert-Value 'secret-ish' (New-Field Boolean)
        $result.Issues[0].Value | Should -Be 'secret-ish'
        $result.Issues[0].Message | Should -Not -BeLike '*secret-ish*'
    }
}

Describe 'Shared rules' {
    It 'gives no value and no issue for null in a <_> field' -ForEach 'Text', 'Number', 'DateTime', 'MultiChoice', 'Geolocation' {
        $result = Convert-Value $null (New-Field $_ @{ Choices = @('A') })
        $result.Value | Should -BeNullOrEmpty
        @($result.Issues).Count | Should -Be 0
    }

    It 'treats an empty list as null' {
        @((Convert-Value @() (New-Field Text)).Issues).Count | Should -Be 0
    }

    It 'converts a one-item list as its item in a single-value field' {
        (Convert-Value @([decimal] 7) (New-Field Number)).Value | Should -Be 7
    }

    It 'rejects a list of two in a single-value field' {
        $result = Convert-Value @('Red', 'Blue') (New-Field Text)
        Get-Code $result | Should -Be 'multiple-values-not-allowed'
        $result.Value | Should -BeNullOrEmpty
    }

    It 'splits a delimited string, trims items and drops empty ones' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        $result = Convert-Value 'Red; Blue;' $field
        $result.Value | Should -Be @('Red', 'Blue')
        @($result.Issues).Count | Should -Be 0
    }

    It 'uses the multiValueDelimiter option' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        (Convert-Value 'Red|Blue' $field (New-Settings -Delimiter '|')).Value | Should -Be @('Red', 'Blue')
    }

    It 'gives identical output for a list and a delimited string' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        $fromList = Convert-Value @('Red', 'Blue') $field
        $fromString = Convert-Value 'Red;Blue' $field
        ($fromList | ConvertTo-Json -Depth 4) | Should -Be ($fromString | ConvertTo-Json -Depth 4)
    }

    It 'treats a single scalar as a one-item list in a multi-value field' {
        (Convert-Value 'Red' (New-Field MultiChoice @{ Choices = @('Red') })).Value | Should -Be @('Red')
    }

    It 'keeps a repeated item once, with a warning' {
        $result = Convert-Value 'Red;Blue;Red' (New-Field MultiChoice @{ Choices = @('Red', 'Blue') })
        $result.Value | Should -Be @('Red', 'Blue')
        Get-Code $result | Should -Be 'duplicate-value-removed'
        $result.Issues[0].Severity | Should -Be 'Warning'
    }

    It 'treats fields with AllowMultipleValues as multi-value' {
        InModuleScope SPListImport { Test-ImportMultiValueField -Field ([pscustomobject]@{ Type = 'Lookup'; AllowMultipleValues = $true }) } | Should -BeTrue
        InModuleScope SPListImport { Test-ImportMultiValueField -Field ([pscustomobject]@{ Type = 'UserMulti' }) } | Should -BeTrue
        InModuleScope SPListImport { Test-ImportMultiValueField -Field ([pscustomobject]@{ Type = 'Choice' }) } | Should -BeFalse
    }
}

Describe 'Text and Note' {
    It 'renders <Name> as <Expected>' -ForEach @(
        @{ Name = 'a string'; Value = ' as is '; Expected = ' as is ' }
        @{ Name = 'the decimal 1234.5'; Value = [decimal] 1234.5; Expected = '1234.5' }
        @{ Name = 'the decimal 1234.50'; Value = [decimal] 1234.50; Expected = '1234.5' }
        @{ Name = 'the decimal 1000000'; Value = [decimal] 1000000; Expected = '1000000' }
        @{ Name = 'the decimal 0.0000001'; Value = [decimal] 0.0000001; Expected = '0.0000001' }
        @{ Name = 'true'; Value = $true; Expected = 'true' }
        @{ Name = 'a date at midnight'; Value = [datetime]::new(2024, 3, 1); Expected = '2024-03-01' }
        @{ Name = 'a date-time'; Value = [datetime]::new(2024, 3, 1, 9, 30, 0); Expected = '2024-03-01T09:30:00' }
        @{ Name = 'a date-time with offset'; Value = [datetimeoffset]::new(2024, 3, 1, 9, 30, 0, [timespan]::FromHours(1)); Expected = '2024-03-01T09:30:00+01:00' }
    ) {
        (Convert-Value $Value (New-Field Text) (New-Settings -Culture 'de-DE')).Value | Should -BeExactly $Expected
    }

    It 'rejects a line break in a Text field' {
        Get-Code (Convert-Value "first`nsecond" (New-Field Text)) | Should -Be 'text-line-break'
        Get-Code (Convert-Value "first`r`nsecond" (New-Field Text)) | Should -Be 'text-line-break'
    }

    It 'keeps line breaks in a plain Note field' {
        (Convert-Value "first`nsecond" (New-Field Note)).Value | Should -BeExactly "first`nsecond"
    }

    It 'encodes rich text so that it shows literally' {
        $field = New-Field Note @{ RichText = $true }
        (Convert-Value 'a < b' $field).Value | Should -BeExactly 'a &lt; b'
        (Convert-Value "<b>x</b> & y`r`nz`nw" $field).Value | Should -BeExactly '&lt;b&gt;x&lt;/b&gt; &amp; y<br>z<br>w'
    }
}

Describe 'SharePoint export values: Text' {
    It 'trims <Case> with the warning text-trimmed' -ForEach @(
        @{ Case = 'a trailing line break'; Value = "Project Alpha`n" }
        @{ Case = 'a leading CRLF and trailing spaces'; Value = "`r`nProject Alpha  " }
        @{ Case = 'a tab and a non-breaking space'; Value = "`tProject Alpha$([char] 0xA0)" }
    ) {
        $result = Convert-Value $Value (New-Field Text) (New-Settings -Export)
        $result.Value | Should -BeExactly 'Project Alpha'
        $result.Issues.Count | Should -Be 1
        $result.Issues[0].Severity | Should -Be 'Warning'
        $result.Issues[0].Code | Should -Be 'text-trimmed'
        $result.Issues[0].Message | Should -BeLike "*'MyText'*"
        $result.Issues[0].Message | Should -Not -BeLike '*Project Alpha*'
    }

    It 'still rejects an inner line break' {
        $result = Convert-Value "first`nsecond`n" (New-Field Text) (New-Settings -Export)
        $result.Value | Should -BeNullOrEmpty
        Get-Code $result | Should -Be 'text-line-break'
    }

    It 'gives no issue when there is nothing to trim' {
        $result = Convert-Value 'Project Alpha' (New-Field Text) (New-Settings -Export)
        $result.Value | Should -BeExactly 'Project Alpha'
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'leaves a Note field unchanged' {
        $result = Convert-Value " first`nsecond`n" (New-Field Note) (New-Settings -Export)
        $result.Value | Should -BeExactly " first`nsecond`n"
        $result.Issues | Should -BeNullOrEmpty
    }

    It 'leaves Text unchanged without the option' {
        (Convert-Value ' as is ' (New-Field Text)).Value | Should -BeExactly ' as is '
        Get-Code (Convert-Value "Project Alpha`n" (New-Field Text)) | Should -Be 'text-line-break'
    }
}

Describe 'SharePoint export values: multi-value delimiter' {
    It 'splits a MultiChoice value at ;#' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        $result = Convert-Value 'Red;#Blue' $field (New-Settings -Export)
        $result.Value | Should -Be @('Red', 'Blue')
        $result.Issues | Should -BeNullOrEmpty
        (Convert-Value ';#Red;#Blue;#' $field (New-Settings -Export)).Value | Should -Be @('Red', 'Blue')
    }

    It 'still splits at the configured delimiter when the value has no ;#' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        (Convert-Value 'Red;Blue' $field (New-Settings -Export)).Value | Should -Be @('Red', 'Blue')
    }

    It 'splits at ; without the option, so #Blue is not a choice' {
        $field = New-Field MultiChoice @{ Choices = @('Red', 'Blue') }
        $result = Convert-Value 'Red;#Blue' $field
        Get-Code $result | Should -Be 'choice-invalid'
        $result.Issues[0].Value | Should -Be '#Blue'
    }
}

Describe 'Number parsing' {
    It 'parses <Text> under <Culture> as <Expected>' -ForEach @(
        @{ Text = '1.234,56'; Culture = 'de-DE'; Expected = 1234.56 }
        @{ Text = '1234,56'; Culture = 'de-DE'; Expected = 1234.56 }
        @{ Text = '1.234'; Culture = 'de-DE'; Expected = 1234 }
        @{ Text = '1,234.56'; Culture = 'invariant'; Expected = 1234.56 }
        @{ Text = '1.5'; Culture = 'invariant'; Expected = 1.5 }
        @{ Text = ' -42 '; Culture = 'invariant'; Expected = -42 }
        @{ Text = '+3'; Culture = 'invariant'; Expected = 3 }
        @{ Text = '.5'; Culture = 'invariant'; Expected = 0.5 }
        @{ Text = "1$([char]0x202F)234,5"; Culture = 'fr-FR'; Expected = 1234.5 }
        @{ Text = '1 234,5'; Culture = 'fr-FR'; Expected = 1234.5 }
        @{ Text = '1,234,567'; Culture = 'en-US'; Expected = 1234567 }
    ) {
        (Convert-Value $Text (New-Field Number) (New-Settings -Culture $Culture)).Value | Should -Be $Expected
    }

    It 'rejects <Text> under <Culture>' -ForEach @(
        @{ Text = '1,5'; Culture = 'invariant' }
        @{ Text = '1,2,3'; Culture = 'invariant' }
        @{ Text = '12,34.5'; Culture = 'invariant' }
        @{ Text = '1.234.5'; Culture = 'de-DE' }
        @{ Text = '1e5'; Culture = 'invariant' }
        @{ Text = 'twelve'; Culture = 'invariant' }
        @{ Text = '-'; Culture = 'invariant' }
        @{ Text = '12 €'; Culture = 'de-DE' }
        @{ Text = '45%'; Culture = 'invariant' }
    ) {
        $result = Convert-Value $Text (New-Field Number) (New-Settings -Culture $Culture)
        Get-Code $result | Should -Be 'number-invalid'
        $result.Value | Should -BeNullOrEmpty
    }

    It 'rejects a boolean or a date for a number field' {
        Get-Code (Convert-Value $true (New-Field Number)) | Should -Be 'number-invalid'
        Get-Code (Convert-Value ([datetime]::Today) (New-Field Number)) | Should -Be 'number-invalid'
    }

    It 'accepts the currency symbol on Currency fields: <Text>' -ForEach @(
        @{ Text = '12,50 €'; Culture = 'de-DE'; Expected = 12.5 }
        @{ Text = "12,50$([char]0x00A0)€"; Culture = 'de-DE'; Expected = 12.5 }
        @{ Text = '$1,234.50'; Culture = 'en-US'; Expected = 1234.5 }
        @{ Text = '-12,50 €'; Culture = 'de-DE'; Expected = -12.5 }
    ) {
        (Convert-Value $Text (New-Field Currency) (New-Settings -Culture $Culture)).Value | Should -Be $Expected
    }

    It 'accepts a percent sign on Number fields shown as percentage and divides by 100' {
        $field = New-Field Number @{ ShowAsPercentage = $true }
        (Convert-Value '45%' $field).Value | Should -Be 0.45
        (Convert-Value '12,5 %' $field (New-Settings -Culture 'de-DE')).Value | Should -Be 0.125
        (Convert-Value '0.45' $field).Value | Should -Be 0.45
    }

    It 'writes a [double]' {
        (Convert-Value '1.5' (New-Field Number)).Value | Should -BeOfType ([double])
    }
}

Describe 'Integer and precision' {
    It 'accepts whole numbers for Integer fields and writes an [int]' {
        $result = Convert-Value '1.000' (New-Field Integer) (New-Settings -Culture 'de-DE')
        $result.Value | Should -Be 1000
        $result.Value | Should -BeOfType ([int])
        (Convert-Value ([decimal] 3.0) (New-Field Integer)).Value | Should -Be 3
    }

    It 'rejects a fraction for an Integer field' {
        Get-Code (Convert-Value ([decimal] 2.5) (New-Field Integer)) | Should -Be 'number-not-integer'
        Get-Code (Convert-Value '2.5' (New-Field Integer)) | Should -Be 'number-not-integer'
    }

    It 'rejects an Integer value outside the 32-bit range' {
        Get-Code (Convert-Value ([decimal] 3000000000) (New-Field Integer)) | Should -Be 'number-invalid'
    }

    It 'rounds to 15 significant digits with a warning' {
        # [decimal]::Parse: a PowerShell [decimal] cast of a string goes through double.
        foreach ($value in [decimal]::Parse('1234567890.1234567', [cultureinfo]::InvariantCulture), '1234567890.1234567') {
            $result = Convert-Value $value (New-Field Number)
            $result.Value | Should -Be ([double] 1234567890.12346)
            Get-Code $result | Should -Be 'number-precision-lost'
            $result.Issues[0].Severity | Should -Be 'Warning'
        }
    }

    It 'gives no warning for 15 significant digits' {
        $result = Convert-Value '123456789012.345' (New-Field Number)
        @($result.Issues).Count | Should -Be 0
        $result.Value | Should -Be ([double] 123456789012.345)
    }
}

Describe 'Boolean' {
    It 'converts <Value> to <Expected>' -ForEach @(
        @{ Value = 'true'; Expected = $true }, @{ Value = 'TRUE'; Expected = $true }, @{ Value = 'Yes'; Expected = $true }
        @{ Value = 'yEs'; Expected = $true }, @{ Value = '1'; Expected = $true }, @{ Value = 'Ja'; Expected = $true }
        @{ Value = 'JA'; Expected = $true }, @{ Value = 'False'; Expected = $false }, @{ Value = 'no'; Expected = $false }
        @{ Value = 'NO'; Expected = $false }, @{ Value = '0'; Expected = $false }, @{ Value = 'Nein'; Expected = $false }
        @{ Value = ' nein '; Expected = $false }
    ) {
        (Convert-Value $Value (New-Field Boolean)).Value | Should -BeExactly $Expected
    }

    It 'accepts native booleans and the numbers 1 and 0' {
        (Convert-Value $false (New-Field Boolean)).Value | Should -BeExactly $false
        (Convert-Value ([decimal] 1) (New-Field Boolean)).Value | Should -BeExactly $true
        (Convert-Value ([decimal] 0) (New-Field Boolean)).Value | Should -BeExactly $false
    }

    It 'rejects <_>' -ForEach 'maybe', 'x', 'oui', '2' {
        Get-Code (Convert-Value $_ (New-Field Boolean)) | Should -Be 'boolean-invalid'
    }

    It 'rejects the number 2' {
        Get-Code (Convert-Value ([decimal] 2) (New-Field Boolean)) | Should -Be 'boolean-invalid'
    }
}

Describe 'Date parsing' {
    BeforeAll { $script:utc = New-Settings -TimeZone 'UTC' }

    It 'accepts a native date-time' {
        (Convert-Value ([datetime]::new(2024, 3, 1, 9, 0, 0)) (New-Field DateTime) $utc).Value | Should -Be '2024-03-01T09:00:00Z'
    }

    It 'uses the dateFormats patterns in order' {
        $settings = New-Settings -DateFormats 'dd.MM.yyyy', 'MM/dd/yyyy' -TimeZone 'UTC'
        (Convert-Value '01.03.2024' (New-Field DateTime) $settings).Value | Should -Be '2024-03-01T00:00:00Z'
        (Convert-Value '03/02/2024' (New-Field DateTime) $settings).Value | Should -Be '2024-03-02T00:00:00Z'
    }

    It 'uses the culture for month names in a pattern' {
        $settings = New-Settings -Culture 'de-DE' -DateFormats 'd. MMMM yyyy' -TimeZone 'UTC'
        (Convert-Value '1. März 2024' (New-Field DateTime) $settings).Value | Should -Be '2024-03-01T00:00:00Z'
    }

    It 'falls back to ISO 8601: <Text>' -ForEach @(
        @{ Text = '2024-03-01'; Expected = '2024-03-01T00:00:00Z' }
        @{ Text = '2024-03-01T09:30'; Expected = '2024-03-01T09:30:00Z' }
        @{ Text = '2024-03-01 09:30:15'; Expected = '2024-03-01T09:30:15Z' }
        @{ Text = '2024-03-01T09:30:15.5'; Expected = '2024-03-01T09:30:15Z' }
        @{ Text = '2024-03-01T09:30:00+02:00'; Expected = '2024-03-01T07:30:00Z' }
        @{ Text = '2024-03-01T09:30:00Z'; Expected = '2024-03-01T09:30:00Z' }
    ) {
        $settings = New-Settings -DateFormats 'dd.MM.yyyy' -TimeZone 'UTC'
        (Convert-Value $Text (New-Field DateTime) $settings).Value | Should -Be $Expected
    }

    It 'tries the culture short date only when no dateFormats are set' {
        $field = New-Field DateTime
        (Convert-Value '01.03.2024' $field (New-Settings -Culture 'de-DE' -TimeZone 'UTC')).Value | Should -Be '2024-03-01T00:00:00Z'
        (Convert-Value '01.03.2024 09:15' $field (New-Settings -Culture 'de-DE' -TimeZone 'UTC')).Value | Should -Be '2024-03-01T09:15:00Z'
        Get-Code (Convert-Value '01.03.2024' $field (New-Settings -Culture 'de-DE' -DateFormats 'yyyyMMdd' -TimeZone 'UTC')) | Should -Be 'date-invalid'
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'the string 45352'; Value = '45352' }
        @{ Name = 'the decimal 45352'; Value = [decimal] 45352 }
        @{ Name = 'a boolean'; Value = $true }
        @{ Name = 'text'; Value = 'next Monday' }
    ) {
        Get-Code (Convert-Value $Value (New-Field DateTime) $utc) | Should -Be 'date-invalid'
    }

    It 'says that numbers are not read as dates' {
        (Convert-Value ([decimal] 45352) (New-Field DateTime) $utc).Issues[0].Message | Should -BeLike '*numbers are not read as dates*'
    }
}

Describe 'Date-time time zone' {
    It 'keeps the wall-clock time on a Berlin site' {
        (Convert-Value '2024-03-01 09:00' (New-Field DateTime)).Value | Should -Be '2024-03-01T08:00:00Z'
        (Convert-Value '2024-07-01 09:00' (New-Field DateTime)).Value | Should -Be '2024-07-01T07:00:00Z'
    }

    It 'takes a value with an offset as that exact instant' {
        (Convert-Value '2024-03-01T09:00:00-05:00' (New-Field DateTime)).Value | Should -Be '2024-03-01T14:00:00Z'
        $native = [datetimeoffset]::new(2024, 3, 1, 9, 0, 0, [timespan]::Zero)
        (Convert-Value $native (New-Field DateTime)).Value | Should -Be '2024-03-01T09:00:00Z'
        (Convert-Value ([datetime]::new(2024, 3, 1, 9, 0, 0, [DateTimeKind]::Utc)) (New-Field DateTime)).Value | Should -Be '2024-03-01T09:00:00Z'
    }

    It 'rejects a local time in the skipped hour' {
        Get-Code (Convert-Value '2024-03-31 02:30' (New-Field DateTime)) | Should -Be 'date-invalid-local-time'
    }

    It 'uses the earlier instant for an ambiguous local time, with a warning' {
        $result = Convert-Value '2024-10-27 02:30' (New-Field DateTime)
        $result.Value | Should -Be '2024-10-27T00:30:00Z'
        Get-Code $result | Should -Be 'date-ambiguous-local-time'
        $result.Issues[0].Severity | Should -Be 'Warning'
    }

    It 'does not depend on the time zone of the machine' {
        (Convert-Value '2024-03-01 09:00' (New-Field DateTime) (New-Settings -TimeZone 'America/New_York')).Value | Should -Be '2024-03-01T14:00:00Z'
    }
}

Describe 'Date-only fields' {
    BeforeAll { $script:dateOnly = New-Field DateTime @{ DateOnly = $true } }

    It 'takes the calendar date of a midnight UTC string on a New York site' {
        $result = Convert-Value '2024-03-01T00:00:00Z' $dateOnly (New-Settings -TimeZone 'America/New_York')
        $result.Value | Should -Be '2024-03-01T05:00:00Z'   # midnight in New York
        @($result.Issues).Count | Should -Be 0
    }

    It 'writes midnight site-local for a plain date' {
        (Convert-Value '2024-03-01' $dateOnly).Value | Should -Be '2024-02-29T23:00:00Z'   # midnight in Berlin
    }

    It 'rejects a time of day' {
        Get-Code (Convert-Value '2024-03-01 14:30' $dateOnly) | Should -Be 'date-has-time'
        Get-Code (Convert-Value ([datetime]::new(2024, 3, 1, 14, 30, 0)) $dateOnly) | Should -Be 'date-has-time'
    }
}

Describe 'Date range' {
    It 'rejects <Value>' -ForEach @(
        @{ Value = '1899-12-31' }, @{ Value = '8901-01-01' }
    ) {
        Get-Code (Convert-Value $Value (New-Field DateTime)) | Should -Be 'date-out-of-range'
    }

    It 'accepts the bounds' {
        @((Convert-Value '1900-01-01' (New-Field DateTime) (New-Settings -TimeZone 'UTC')).Issues).Count | Should -Be 0
        @((Convert-Value '8900-12-31' (New-Field DateTime) (New-Settings -TimeZone 'UTC')).Issues).Count | Should -Be 0
    }
}

Describe 'Choice and MultiChoice' {
    BeforeAll {
        $script:choice = New-Field Choice @{ Choices = @('Not Started', 'In Progress', 'Done'); FillInChoice = $false }
        $script:multi = New-Field MultiChoice @{ Choices = @('Red', 'Blue'); FillInChoice = $false }
    }

    It 'writes the field''s own spelling of the choice' {
        (Convert-Value 'in progress' $choice).Value | Should -BeExactly 'In Progress'
        (Convert-Value '  DONE ' $choice).Value | Should -BeExactly 'Done'
    }

    It 'rejects an unknown choice without fill-in' {
        $result = Convert-Value 'Paused' $choice
        Get-Code $result | Should -Be 'choice-invalid'
        $result.Issues[0].Value | Should -Be 'Paused'
        $result.Value | Should -BeNullOrEmpty
    }

    It 'writes an unknown choice as given when fill-in is allowed, with a warning' {
        $fillIn = New-Field Choice @{ Choices = @('Open'); FillInChoice = $true }
        $result = Convert-Value 'Paused' $fillIn
        $result.Value | Should -BeExactly 'Paused'
        Get-Code $result | Should -Be 'choice-fill-in'
        $result.Issues[0].Severity | Should -Be 'Warning'
    }

    It 'canonicalizes each MultiChoice item and writes an array' {
        $result = Convert-Value 'red;BLUE' $multi
        , $result.Value | Should -BeOfType ([string[]])
        $result.Value | Should -BeExactly @('Red', 'Blue')
    }

    It 'names the unmatched MultiChoice item' {
        $result = Convert-Value 'Red;Green' $multi
        Get-Code $result | Should -Be 'choice-invalid'
        $result.Issues[0].Value | Should -Be 'Green'
        $result.Value | Should -BeNullOrEmpty
    }

    It 'removes items that are equal after canonicalization' {
        $result = Convert-Value @('Red', 'red') $multi
        $result.Value | Should -Be @('Red')
        Get-Code $result | Should -Be 'duplicate-value-removed'
    }

    It 'accepts fill-in items on a MultiChoice field that allows them' {
        $fillIn = New-Field MultiChoice @{ Choices = @('Red'); FillInChoice = $true }
        $result = Convert-Value 'Red;Green' $fillIn
        $result.Value | Should -Be @('Red', 'Green')
        Get-Code $result | Should -Be 'choice-fill-in'
    }
}

Describe 'URL' {
    It 'uses the address as description when there is none' {
        (Convert-Value 'https://contoso.sharepoint.com/sites/projects' (New-Field URL)).Value |
            Should -BeExactly 'https://contoso.sharepoint.com/sites/projects, https://contoso.sharepoint.com/sites/projects'
    }

    It 'splits address and description at the first comma and space' {
        (Convert-Value 'https://contoso.sharepoint.com/sites/projects, Project site' (New-Field URL)).Value |
            Should -BeExactly 'https://contoso.sharepoint.com/sites/projects, Project site'
        (Convert-Value 'https://example.com/a,b, Plan, draft' (New-Field URL)).Value | Should -BeExactly 'https://example.com/a,b, Plan, draft'
    }

    It 'accepts mailto' {
        @((Convert-Value 'mailto:pmo@example.com, PMO' (New-Field URL)).Issues).Count | Should -Be 0
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'a relative path'; Value = '/sites/projects' }
        @{ Name = 'ftp'; Value = 'ftp://example.com/file.txt' }
        @{ Name = 'file'; Value = 'file:///C:/temp/a.txt' }
        @{ Name = 'text'; Value = 'see intranet' }
        @{ Name = 'an address over 255 characters'; Value = 'https://example.com/' + ('a' * 236) }
        @{ Name = 'a number'; Value = [decimal] 5 }
    ) {
        $result = Convert-Value $Value (New-Field URL)
        Get-Code $result | Should -Be 'url-invalid'
        $result.Value | Should -BeNullOrEmpty
    }

    It 'accepts an address of exactly 255 characters' {
        @((Convert-Value ('https://example.com/' + ('a' * 235)) (New-Field URL)).Issues).Count | Should -Be 0
    }
}

Describe 'Conversion stage' {
    BeforeAll {
        function New-StageContext {
            param([object[]] $Records, [hashtable] $Options = @{})
            $options = & (Get-Module SPListImport) {
                param($O) Get-ImportOption -BoundParameters (@{ SiteUrl = 'https://contoso.sharepoint.com/sites/pmo'; List = 'Projects' } + $O)
            } $Options
            $fields = @(
                New-Field Text @{ InternalName = 'Title' }
                New-Field Number @{ InternalName = 'Budget' }
                New-Field DateTime @{ InternalName = 'DueDate' }
                New-Field MultiChoice @{ InternalName = 'Colors'; Choices = @('Red', 'Blue') }
            )
            $mapping = [pscustomobject]@{ Rows = @(
                    [pscustomobject]@{ SourceField = 'Name'; TargetInternalName = 'Title'; TargetType = 'Text' }
                    [pscustomobject]@{ SourceField = 'Budget'; TargetInternalName = 'Budget'; TargetType = 'Number' }
                    [pscustomobject]@{ SourceField = 'Due'; TargetInternalName = 'DueDate'; TargetType = 'DateTime' }
                    [pscustomobject]@{ SourceField = 'Colors'; TargetInternalName = 'Colors'; TargetType = 'MultiChoice' }
                    [pscustomobject]@{ SourceField = 'Ignored'; TargetInternalName = $null; TargetType = $null }
                )
            }
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($record in $Records) { $list.Add($record) }
            @{
                Options = $options; Records = $list; Mapping = $mapping; Connection = $null
                Schema = [pscustomobject]@{ Fields = $fields; TimeZone = [pscustomobject]@{ TimeZoneInfo = [TimeZoneInfo]::FindSystemTimeZoneById('Europe/Berlin') } }
            }
        }
        function New-Record([int] $Row, [System.Collections.Specialized.OrderedDictionary] $Fields) {
            & (Get-Module SPListImport) { param($R, $F) New-SourceRecord -Source 'projects.csv' -Display "projects.csv, row $R" -Fields $F } $Row $Fields
        }
        function Invoke-Stage($Context) { & (Get-Module SPListImport) { param($C) ConvertTo-ImportValue -Context $C } $Context }
    }

    It 'converts every record, keeps bad values to their own record, and leaves nulls out' {
        $records = foreach ($row in 1..100) {
            $budget = if ($row -eq 3) { 'lots' } else { "$row,5" }
            New-Record $row ([ordered]@{ Name = "Project $row"; Budget = $budget; Due = '01.03.2024'; Colors = 'red;Blue'; Ignored = 'x' })
        }
        $records[4].Fields['Due'] = $null
        $context = New-StageContext -Records $records -Options @{ Culture = 'de-DE' }

        $information = @(Invoke-Stage $context 6>&1)
        "$($information[-1].MessageData)" | Should -Be 'Converted 100 record(s) into 4 field(s): 1 with errors, 0 with warnings only.'

        @($context.Records | Where-Object { $_.Issues.Count -gt 0 }).Count | Should -Be 1
        $bad = $context.Records[2]
        $bad.Issues[0].Code | Should -Be 'number-invalid'
        $bad.Issues[0].Field | Should -Be 'Budget'
        $bad.Issues[0].Value | Should -Be 'lots'
        $bad.Values.Contains('Budget') | Should -BeFalse
        $bad.Values['Title'] | Should -Be 'Project 3'

        $first = $context.Records[0]
        @($first.Values.Keys) | Should -Be @('Title', 'Budget', 'DueDate', 'Colors')
        $first.Values['Budget'] | Should -Be 1.5
        $first.Values['DueDate'] | Should -Be '2024-02-29T23:00:00Z'
        $first.Values['Colors'] | Should -Be @('Red', 'Blue')
        $context.Records[4].Values.Contains('DueDate') | Should -BeFalse
    }

    It 'skips empty records' {
        $empty = New-Record 1 ([ordered]@{ Name = $null })
        $empty.Status = 'Empty'
        $context = New-StageContext -Records @($empty)
        Invoke-Stage $context 6>$null
        $empty.Values | Should -BeNullOrEmpty
    }

    It 'uses the multiValueDelimiter option' {
        $record = New-Record 1 ([ordered]@{ Colors = 'Red|Blue' })
        $context = New-StageContext -Records @($record) -Options @{ MultiValueDelimiter = '|' }
        Invoke-Stage $context 6>$null
        $record.Values['Colors'] | Should -Be @('Red', 'Blue')
    }
}
