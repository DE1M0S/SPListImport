# Run-level errors (design D6). Every run-level failure is an ErrorRecord with
# a stable ErrorId of the form 'SPListImport.<Name>', so scripts can catch it
# by ID. Record-level problems never throw; they become record issues.
#
# Error messages never contain source values or secrets (import-reporting D5).

function New-ImportError {
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Creates an in-memory object only.')]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z]+$')]
        [string] $Name,

        [Parameter(Mandatory)]
        [string] $Message,

        [System.Management.Automation.ErrorCategory] $Category = 'InvalidArgument',

        [object] $TargetObject,

        [System.Exception] $InnerException
    )

    $exception = [System.InvalidOperationException]::new($Message, $InnerException)
    [System.Management.Automation.ErrorRecord]::new($exception, "SPListImport.$Name", $Category, $TargetObject)
}
