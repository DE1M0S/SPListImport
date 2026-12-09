# Pinned PowerShell module dependencies for SPListImport.
# Hand-authored source of truth. Installed repo-locally into .modules/ by
# build/Install-Dependencies.ps1. Bump deliberately and record why in
# docs/SESSION_LOG.md (see CONTRIBUTING.md, "Dependency pins").
@{
    # Runtime dependencies
    'PnP.PowerShell'   = '3.5.0'   # SharePoint Online integration (requires PowerShell 7.4+)
    'ImportExcel'      = '7.8.10'  # XLSX reading/writing without Excel installed

    # Development dependencies
    'Pester'           = '6.3.0'   # Unit and integration tests
    'PSScriptAnalyzer' = '1.25.0'  # Lint
}
