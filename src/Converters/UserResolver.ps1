# User resolver (field-resolvers D2): User and UserMulti values.
#
# Accepted values: e-mail addresses, user principal names and claims login
# names; SharePoint group names where the field allows groups. Display names
# are rejected because they can be ambiguous, unless the option
# resolveUserDisplayNames is on (user-display-name-resolution): then a name
# must match exactly one person among the site users and the directory.
#
#   1. Site users (Get-PnPUser, loaded once per run), matched on e-mail,
#      login name and the account part of the login name (the UPN).
#   2. Misses: SharePoint's people picker (read-only, the API the UI uses).
#      A user found there but not yet in the site is valid with the warning
#      user-will-be-added; Complete-ImportUserResolution adds the user to
#      the site during a real import only.
#
# Issue messages never contain the identifier (D5); it is in Issue.Value.

$script:UserEmailPattern = '^[^@\s|]+@[^@\s|]+\.[^@\s|]+$'
$script:ClaimsLoginPattern = '^[ic]:0[^|]*\|[^|]*\|\S'
$script:PersonLoginPrefix = 'i:0#.f|membership|*'
$script:PeoplePickerUrl = '/_api/SP.UI.ApplicationPages.ClientPeoplePickerWebServiceInterface.clientPeoplePickerResolveUser'

function Get-ImportLoginAccount {
    # 'i:0#.f|membership|adele@contoso.com' -> 'adele@contoso.com'
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()] [string] $LoginName)
    if (-not $LoginName) { return $null }
    $index = $LoginName.LastIndexOf('|')
    if ($index -ge 0) { $LoginName.Substring($index + 1) } else { $LoginName }
}

function Add-ImportPrincipalIndexEntry {
    param($Index, [AllowNull()] [string] $Key, $Principal)
    if (-not $Key) { return }
    $list = $null
    if (-not $Index.TryGetValue($Key, [ref] $list)) {
        $list = [System.Collections.Generic.List[object]]::new()
        $Index[$Key] = $list
    }
    if (-not ($list | Where-Object Id -EQ $Principal.Id)) { $list.Add($Principal) }
}

function Get-ImportSiteUserIndex {
    # identifier (e-mail, login name, account) -> site users; loaded once per run.
    # The same pass builds SiteUsersByTitle (Get-ImportSiteUserTitleIndex).
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Settings)
    $index = Get-ImportResolverData -Settings $Settings -Name 'SiteUsers'
    if ($null -ne $index) { return , $index }

    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $index = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $byTitle = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($user in @(Get-PnPUser @connection)) {
        $loginName = Get-ImportLoadedValue $user 'LoginName'
        $principal = [pscustomobject]@{ Id = [int] (Get-ImportLoadedValue $user 'Id'); LoginName = $loginName }
        foreach ($key in (Get-ImportLoadedValue $user 'Email'), $loginName, (Get-ImportLoginAccount $loginName)) {
            Add-ImportPrincipalIndexEntry -Index $index -Key $key -Principal $principal
        }
        # Display names of persons only: no groups, no system accounts.
        if ($loginName -like $script:PersonLoginPrefix) {
            $title = "$(Get-ImportLoadedValue $user 'Title')".Trim()
            Add-ImportPrincipalIndexEntry -Index $byTitle -Key $title -Principal $principal
        }
    }
    Set-ImportResolverData -Settings $Settings -Name 'SiteUsersByTitle' -Data $byTitle
    Set-ImportResolverData -Settings $Settings -Name 'SiteUsers' -Data $index
    , $index
}

function Get-ImportSiteUserTitleIndex {
    # display name -> site users who are persons; built with Get-ImportSiteUserIndex.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Settings)
    $null = Get-ImportSiteUserIndex -Settings $Settings
    , (Get-ImportResolverData -Settings $Settings -Name 'SiteUsersByTitle')
}

function Get-ImportSiteGroupIndex {
    # group name -> SharePoint group of the site; loaded once per run.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Settings)
    $index = Get-ImportResolverData -Settings $Settings -Name 'SiteGroups'
    if ($null -ne $index) { return , $index }

    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $index = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($group in @(Get-PnPGroup @connection)) {
        $title = Get-ImportLoadedValue $group 'Title'
        if ($title) {
            $index[$title] = [pscustomobject]@{ Id = [int] (Get-ImportLoadedValue $group 'Id'); LoginName = $title }
        }
    }
    Set-ImportResolverData -Settings $Settings -Name 'SiteGroups' -Data $index
    , $index
}

function Get-ImportSelectionGroupMember {
    # Members of the field's selection group (ID and login name); once per group and run.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [int] $GroupId, [Parameter(Mandatory)] $Settings)
    $name = "SelectionGroup|$GroupId"
    $members = Get-ImportResolverData -Settings $Settings -Name $name
    if ($null -ne $members) { return , $members }

    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    $members = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($member in @(Get-PnPGroupMember -Group $GroupId @connection)) {
        $null = $members.Add("id:$(Get-ImportLoadedValue $member 'Id')")
        $loginName = Get-ImportLoadedValue $member 'LoginName'
        if ($loginName) { $null = $members.Add($loginName) }
    }
    Set-ImportResolverData -Settings $Settings -Name $name -Data $members
    , $members
}

function Invoke-ImportPeoplePicker {
    <#
    .SYNOPSIS
        Asks SharePoint's people picker for one identifier (read-only).
        Returns the login names of the exactly matching principals. With
        -DisplayName, the identifier is a display name: only users count,
        and only those whose DisplayText equals it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Identifier,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings,
        [switch] $DisplayName
    )

    $connection = Get-ImportResolverConnectionArgument -Settings $Settings
    # PrincipalType: 1 = users, 4 = security groups. PrincipalSource 15 = all.
    # Display names look for users only: group names are handled before.
    $principalType = if ($Field.UserSelectionMode -eq 'PeopleAndGroups' -and -not $DisplayName) { 5 } else { 1 }
    $body = @{
        queryParams = @{
            QueryString              = $Identifier
            PrincipalSource          = 15
            PrincipalType            = $principalType
            AllowEmailAddresses      = $false
            AllowMultipleEntities    = $false
            MaximumEntitySuggestions = 10
        }
    }
    $response = Invoke-PnPSPRestMethod -Method Post -Url $script:PeoplePickerUrl -Content $body @connection
    $payload = Get-ObjectPropertyValue $response 'value'
    if ($null -eq $payload) { $payload = $response }
    $entity = if ($payload -is [string]) { $payload | ConvertFrom-Json } else { $payload }

    # Only exact matches count: the picker also suggests similar principals.
    $account = Get-ImportLoginAccount $Identifier
    $isMatch = if ($DisplayName) {
        # The picker also resolves prefixes, so the resolved entity is checked too.
        {
            param($Candidate)
            $key = Get-ObjectPropertyValue $Candidate 'Key'
            $key -and "$(Get-ObjectPropertyValue $Candidate 'DisplayText')".Trim() -eq $Identifier.Trim()
        }
    } else {
        {
            param($Candidate)
            $key = Get-ObjectPropertyValue $Candidate 'Key'
            $email = Get-ObjectPropertyValue (Get-ObjectPropertyValue $Candidate 'EntityData') 'Email'
            $key -and ($key -eq $Identifier -or (Get-ImportLoginAccount $key) -eq $account -or $email -eq $account)
        }
    }
    if (Get-ObjectPropertyValue $entity 'IsResolved') {
        if (-not $DisplayName -or (& $isMatch $entity)) { return [string] (Get-ObjectPropertyValue $entity 'Key') }
        return
    }
    foreach ($candidate in @(Get-ObjectPropertyValue $entity 'MultipleMatches')) {
        if ($null -ne $candidate -and (& $isMatch $candidate)) { [string] (Get-ObjectPropertyValue $candidate 'Key') }
    }
}

function Test-ImportSelectionGroupMember {
    param($Principal, $Field, $Settings)
    $groupId = [int] $Field.UserSelectionGroup
    if ($groupId -le 0) { return $true }
    if ($null -eq $Principal.Id) { return $false }   # not in the site, so in no site group
    $members = Get-ImportSelectionGroupMember -GroupId $groupId -Settings $Settings
    $members.Contains("id:$($Principal.Id)") -or ($Principal.LoginName -and $members.Contains($Principal.LoginName))
}

function Resolve-ImportUserValue {
    # Resolver for User and UserMulti (contract in ResolverCache.ps1).
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [object[]] $Values,
        [Parameter(Mandatory)] $Field,
        [Parameter(Mandatory)] $Settings
    )
    $name = $Field.InternalName
    $allowsGroups = $Field.UserSelectionMode -eq 'PeopleAndGroups'

    foreach ($value in $Values) {
        $text = (ConvertTo-ImportInvariantText $value).Trim()
        $isIdentifier = $text -match $script:UserEmailPattern -or $text -match $script:ClaimsLoginPattern
        $siteUsers = $null
        $principals = @()
        $isPending = $false
        $matchedBy = $null

        if (-not $isIdentifier) {
            $group = $null
            if ($allowsGroups -and (Get-ImportSiteGroupIndex -Settings $Settings).TryGetValue($text, [ref] $group)) {
                if (Test-ImportSelectionGroupMember -Principal $group -Field $Field -Settings $Settings) {
                    New-ImportResolution -Value $group.Id
                } else {
                    New-ImportResolution -Code 'user-not-in-selection-group' `
                        -Message "The group is not a member of the SharePoint group that the field '$name' restricts selection to."
                }
                continue
            }
            if (-not $Settings.ResolveUserDisplayNames) {
                $accepted = if ($allowsGroups) { 'an e-mail address, user principal name, claims login name or the name of a site group' }
                else { 'an e-mail address, user principal name or claims login name' }
                New-ImportResolution -Code 'user-identifier-invalid' `
                    -Message "The value for the person field '$name' is not $accepted. Display names are not accepted (see the option resolveUserDisplayNames)."
                continue
            }

            # Display name (D3): the union of the site users and the directory,
            # by account. The directory is asked even after a unique site
            # match, because a namesake there makes the name ambiguous.
            $matchedBy = 'DisplayName'
            $siteUsers = Get-ImportSiteUserIndex -Settings $Settings
            $persons = [ordered]@{}
            $found = $null
            if ((Get-ImportSiteUserTitleIndex -Settings $Settings).TryGetValue($text, [ref] $found)) {
                foreach ($principal in $found) { $persons[(Get-ImportLoginAccount $principal.LoginName)] = $principal }
            }
            foreach ($login in @(Invoke-ImportPeoplePicker -Identifier $text -Field $Field -Settings $Settings -DisplayName)) {
                $account = Get-ImportLoginAccount $login
                if ($persons.Contains($account)) { continue }
                $known = $null
                $persons[$account] = if ($siteUsers.TryGetValue($login, [ref] $known) -and $known.Count -eq 1) { $known[0] }
                else { [pscustomobject]@{ Id = $null; LoginName = $login } }
            }
            $principals = @($persons.Values)
            $isPending = $principals.Count -eq 1 -and $null -eq $principals[0].Id
        } else {
            $siteUsers = Get-ImportSiteUserIndex -Settings $Settings
            $found = $null
            $principals = @(if ($siteUsers.TryGetValue($text, [ref] $found)) { $found })
            if ($principals.Count -eq 0) {
                $logins = @(Invoke-ImportPeoplePicker -Identifier $text -Field $Field -Settings $Settings | Select-Object -Unique)
                if ($logins.Count -gt 1) {
                    New-ImportResolution -Code 'user-ambiguous' -Message "The user value for the field '$name' matches $($logins.Count) users."
                    continue
                }
                if ($logins.Count -eq 1) {
                    $known = $null
                    if ($siteUsers.TryGetValue($logins[0], [ref] $known) -and $known.Count -eq 1) {
                        $principals = @($known[0])
                    } else {
                        $principals = @([pscustomobject]@{ Id = $null; LoginName = $logins[0] })
                        $isPending = $true
                    }
                }
            }
        }

        if ($principals.Count -eq 0) {
            New-ImportResolution -Code 'user-not-found' -Message "The user for the field '$name' was not found."
        } elseif ($principals.Count -gt 1) {
            New-ImportResolution -Code 'user-ambiguous' -Message "The user value for the field '$name' matches $($principals.Count) users."
        } elseif (-not (Test-ImportSelectionGroupMember -Principal $principals[0] -Field $Field -Settings $Settings)) {
            New-ImportResolution -Code 'user-not-in-selection-group' `
                -Message "The user is not a member of the SharePoint group that the field '$name' restricts selection to."
        } elseif ($isPending) {
            $pending = [pscustomobject]@{ PSTypeName = 'SPListImport.PendingUser'; LoginName = $principals[0].LoginName }
            New-ImportResolution -Value $pending -Severity Warning -Code 'user-will-be-added' -MatchedBy $matchedBy `
                -Message "The user for the field '$name' is not yet a member of the site. A real import adds the user to the site before writing; a dry run does not."
        } else {
            New-ImportResolution -Value $principals[0].Id -MatchedBy $matchedBy
        }
    }
}

function Test-ImportPendingUser {
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()] $Value)
    $null -ne $Value -and $Value.PSObject.TypeNames -contains 'SPListImport.PendingUser'
}

function Complete-ImportUserResolution {
    <#
    .SYNOPSIS
        Real import only (never in a dry run): adds each resolved user who is
        not yet in the site ("ensure user", New-PnPUser), once per distinct
        user, and replaces the pending values of Valid records by user IDs.
        Every addition goes to $Context.UserAdditions for the report. A
        record whose user cannot be added is Failed with user-ensure-failed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Context)

    if ($Context.IsDryRun) { return }
    if (-not $Context.ContainsKey('UserAdditions') -or $null -eq $Context.UserAdditions) {
        $Context.UserAdditions = [System.Collections.Generic.List[object]]::new()
    }
    $connection = if ($Context.Connection) { @{ Connection = $Context.Connection } } else { @{} }
    $ids = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($record in $Context.Records) {
        $recordValues = Get-ObjectPropertyValue $record 'Values'
        if ($record.Status -ne 'Valid' -or $null -eq $recordValues) { continue }
        foreach ($fieldName in @($recordValues.Keys)) {
            $value = $recordValues[$fieldName]
            $items = @($value)
            if (-not ($items | Where-Object { Test-ImportPendingUser $_ })) { continue }

            $failed = $false
            $resolved = foreach ($item in $items) {
                if (-not (Test-ImportPendingUser $item)) { $item; continue }
                if (-not $ids.ContainsKey($item.LoginName)) {
                    try {
                        $user = New-PnPUser -LoginName $item.LoginName @connection
                        $ids[$item.LoginName] = [int] (Get-ImportLoadedValue $user 'Id')
                        $Context.UserAdditions.Add([pscustomobject]@{ LoginName = $item.LoginName; Id = $ids[$item.LoginName] })
                    } catch {
                        $ids[$item.LoginName] = $null
                    }
                }
                if ($null -eq $ids[$item.LoginName]) {
                    $failed = $true
                    Add-SourceRecordIssue -Record $record -Severity Error -Code 'user-ensure-failed' -Field $fieldName -Value $item.LoginName `
                        -Message "A user for the field '$fieldName' could not be added to the site."
                    continue
                }
                $ids[$item.LoginName]
            }
            if ($failed) {
                $record.Status = 'Failed'
            } elseif ($value -is [System.Collections.IList]) {
                $recordValues[$fieldName] = @($resolved)
            } else {
                $recordValues[$fieldName] = $resolved
            }
        }
    }
    if ($Context.UserAdditions.Count -gt 0) {
        Write-Information -MessageData "Added $($Context.UserAdditions.Count) user(s) to the site before writing." -Tags 'SPListImport', 'Resolution'
    }
}
