# SharePoint Online clouds the importer supports (sharepoint-connection,
# add-national-cloud-support design D1). A site belongs to the cloud whose
# HostSuffix its host ends in (https://<tenant>.<HostSuffix>/...). Sign-in
# passes AzureEnvironment to Connect-PnPOnline, except for Production.
# Order matters only for the "Supported:" list in error messages.
@{
    Clouds = @(
        @{ HostSuffix = 'sharepoint.com'; AzureEnvironment = 'Production'; Name = 'worldwide' }
        @{ HostSuffix = 'sharepoint.us'; AzureEnvironment = 'USGovernmentHigh'; Name = 'US Government GCC High' }
        @{ HostSuffix = 'sharepoint-mil.us'; AzureEnvironment = 'USGovernmentDoD'; Name = 'US Government DoD' }
        @{ HostSuffix = 'sharepoint.cn'; AzureEnvironment = 'China'; Name = 'China (21Vianet)' }
    )
}
