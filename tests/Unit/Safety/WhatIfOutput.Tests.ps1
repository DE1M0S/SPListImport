# A dry run started with -WhatIf must not print "What if:" lines for the
# importer's own internal steps. ForEach-Object in its member-name form
# (`ForEach-Object Name`, `% Name`, `-MemberName`) supports ShouldProcess and
# prints "What if: Performing the operation 'Retrieve the value for property'"
# under -WhatIf. Module code uses the script block form instead.

BeforeDiscovery {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
}

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path

    # Returns "<line>: <text>" for each ForEach-Object call in member-name form.
    function Find-MemberNameForEach([System.Management.Automation.Language.Ast] $Ast) {
        $calls = $Ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -in @('ForEach-Object', '%', 'foreach')
            }, $true)
        foreach ($call in $calls) {
            $arguments = @($call.CommandElements | Select-Object -Skip 1)
            $memberName = $false
            for ($i = 0; $i -lt $arguments.Count; $i++) {
                $element = $arguments[$i]
                if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                    if ('MemberName' -like "$($element.ParameterName)*" -and $element.ParameterName.Length -ge 2) { $memberName = $true }
                    if (-not $element.Argument) { $i++ }   # skip the parameter's value
                    continue
                }
                if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $memberName = $true }
                break   # the first positional argument decides
            }
            if ($memberName) { "$($call.Extent.StartLineNumber): $($call.Extent.Text)" }
        }
    }

    function Find-InText([string] $Text) {
        Find-MemberNameForEach ([System.Management.Automation.Language.Parser]::ParseInput($Text, [ref] $null, [ref] $null))
    }
}

Describe 'No ForEach-Object member-name calls in module code' {
    It 'the scanner finds the member-name forms and ignores script blocks' {
        @(Find-InText '$a | ForEach-Object Name').Count | Should -Be 1
        @(Find-InText '$a | % Name').Count | Should -Be 1
        @(Find-InText '$a | ForEach-Object -MemberName Name').Count | Should -Be 1
        @(Find-InText "`$a | ForEach-Object 'Name'").Count | Should -Be 1
        @(Find-InText '$a | ForEach-Object { $_.Name }').Count | Should -Be 0
        @(Find-InText '$a | ForEach-Object -Process { $_.Name }').Count | Should -Be 0
        @(Find-InText '$a | ForEach-Object -Begin { 1 } -Process { $_ }').Count | Should -Be 0
    }

    It '<RelativePath> has none' -ForEach @(
        Get-ChildItem -Path (Join-Path $RepoRoot 'src') -Recurse -Include '*.ps1', '*.psm1' |
            ForEach-Object { @{ Path = $_.FullName; RelativePath = [IO.Path]::GetRelativePath($RepoRoot, $_.FullName) } }
    ) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref] $null, [ref] $null)
        @(Find-MemberNameForEach $ast) | Should -BeNullOrEmpty -Because 'ForEach-Object <Member> prints "What if:" lines under -WhatIf; use ForEach-Object { $_.<Member> }'
    }
}
