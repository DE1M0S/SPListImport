# PSScriptAnalyzer settings (hand-authored). Used by build/Invoke-Checks.ps1.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Build scripts write progress to the host on purpose.
        'PSAvoidUsingWriteHost'
    )
}
