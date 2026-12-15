@{
    RootModule           = 'SPListImport.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = 'ff0b23c9-0c43-45f0-9a1c-4b445bf8a73d'
    Author               = 'SPListImport contributors'
    Copyright            = '(c) SPListImport contributors. MIT License.'
    Description          = 'Imports structured data (XLSX, CSV, TSV, JSON, XML) into existing SharePoint Online lists, driven by the target list schema, and exports list items to CSV, XLSX or JSON in the same value forms.'
    # 7.4.6 is the oldest tested version (CI job oldest-pwsh). Older 7.4
    # releases bundle JsonSchema.Net 5.2.x, which the profile validator does
    # not support. PowerShell refuses to load the module below this version.
    PowerShellVersion    = '7.4.6'
    CompatiblePSEditions = @('Core')

    # Exact pins. Must match build/dependencies.psd1 (checked by
    # tests/Unit/Manifest.Tests.ps1).
    RequiredModules      = @(
        @{ ModuleName = 'PnP.PowerShell'; RequiredVersion = '3.5.0' }
        @{ ModuleName = 'ImportExcel'; RequiredVersion = '7.8.10' }
    )

    FunctionsToExport    = @('Import-SPListData', 'Export-SPListData')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags       = @('SharePoint', 'SharePointOnline', 'PnP', 'Import', 'Export', 'Excel', 'CSV')
            LicenseUri = 'https://opensource.org/licenses/MIT'
        }
    }
}
