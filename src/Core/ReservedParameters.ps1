# Reserved parameters (import-command: "Reserved parameters fail until
# implemented"; change reject-unimplemented-parameters, design D1-D3).
#
# Import-SPListData declares some parameters for features that are not
# implemented yet. Using one stops the run before anything is read, so a
# parameter that does nothing can never look as if it worked (-ResumeFrom
# with -Execute would otherwise import every record again).
#
# The change that implements a feature removes its entries here and the
# "Not implemented yet" marker from the parameter's help.

# Parameter name -> the feature it is reserved for.
$script:ReservedImportParameters = [ordered]@{
    InteractiveMapping = 'mapping assistance'
    Preview            = 'mapping assistance'
    SaveProfile        = 'mapping assistance'
    ResumeFrom         = 'import resume'
    IncludeUnknown     = 'import resume'
}

function Assert-ImportParameterImplemented {
    # Throws SPListImport.ParameterNotImplemented if a reserved parameter is
    # requested: a switch that is set, or any other parameter that is bound
    # (even to an empty value). A switch set to $false requests nothing.
    # The message names the parameters, never their values.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary] $BoundParameters
    )

    $requested = foreach ($name in $script:ReservedImportParameters.Keys) {
        if ($BoundParameters.Keys -notcontains $name) { continue }
        $value = $BoundParameters[$name]
        if ($value -is [System.Management.Automation.SwitchParameter] -and -not $value.IsPresent) { continue }
        if ($value -is [bool] -and -not $value) { continue }
        $name
    }
    if (-not $requested) { return }

    $parts = @($requested | ForEach-Object { "-$_ ($($script:ReservedImportParameters[$_]))" })
    $message = if ($parts.Count -eq 1) {
        "The parameter $($parts[0]) is reserved for a feature that is not implemented yet. " +
        'It has no effect, so the run was stopped before anything was read. Run the import without it.'
    } else {
        "The parameters $($parts -join ', ') are reserved for features that are not implemented yet. " +
        'They have no effect, so the run was stopped before anything was read. Run the import without them.'
    }
    throw (New-ImportError -Name 'ParameterNotImplemented' -Category NotImplemented -Message $message)
}
