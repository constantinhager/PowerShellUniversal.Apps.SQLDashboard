function Get-SqlWizardCustomerAccess {
    <#
    .SYNOPSIS
        Resolves the caller's PSU roles to the customers and permissions they grant.

    .DESCRIPTION
        Returns a hashtable that maps each customer ID the caller may access to
        the highest permission, Author or Read. Customer roles from the
        CustomerRole table grant the access, either by the PSU role name or by
        the claim value of the role's identity group among the caller's roles:
        with Windows authentication PSU passes the user's group SIDs as roles
        but does not add the roles mapped to them by claim. The group's claim
        value is looked up once and kept for 15 minutes. A caller with the PSU role
        Administrator gets Author on every customer. Every data access function
        uses this result, so the customer check lives in one place (spec A6).
        A deactivated customer (plan P15) grants nothing, also not to an
        Administrator, unless an Administrator asks with -IncludeDeactivated.
        A role with the permission Admin (plan P30) counts as Author here;
        with -Administered the function returns instead only the customers
        the caller may administer, each with the value Admin: every customer
        for an Administrator, otherwise those of the caller's Admin roles.
        A role with the permission StepMaintainer (plan P35) counts as Read
        here; with -StepMaintained the function returns instead only the
        customers whose steps the caller maintains, each with the value
        StepMaintainer: every customer for an Administrator.
        A role with the permission OwnerTeam (plan P49) grants nothing here:
        an owner team sees its requests only. With -OwnerTeam the function
        returns instead the customers of the caller's owner team roles, each
        with the IDs of those teams as a string array; an Administrator gets
        no entries, because Author on every customer covers the requests.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection to the wizard database.

    .PARAMETER Transaction
        Active transaction on the connection, when the caller runs one.

    .PARAMETER IncludeDeactivated
        Also returns deactivated customers, for an Administrator only; the
        customer admin page uses it to list and reactivate them.

    .PARAMETER Administered
        Returns only the customers the caller may administer: change their
        profiles and, when they manage their software, their software.

    .PARAMETER StepMaintained
        Returns only the customers whose custom steps the caller may enable,
        deprecate, and retire.

    .PARAMETER OwnerTeam
        Returns only the customers of the caller's owner team roles, each with
        the IDs of the teams the caller belongs to.
    .EXAMPLE
        $access = Get-SqlWizardCustomerAccess -Context $context -Connection $connection

        Returns, for example, @{ '<customer id>' = 'Author' }.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Connection,

        [Parameter()]
        [System.Object]
        $Transaction,

        [Parameter()]
        [switch]
        $IncludeDeactivated,

        [Parameter()]
        [switch]
        $Administered,

        [Parameter()]
        [switch]
        $StepMaintained,

        [Parameter()]
        [switch]
        $OwnerTeam
    )

    $access = @{}

    if ($Context.IsAdministrator -and $OwnerTeam) {
        return $access
    }
    if ($Context.IsAdministrator) {
        $administratorQuery = @{ All = [int]$IncludeDeactivated.IsPresent }
        foreach ($row in Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -Parameter $administratorQuery -CommandText 'SELECT Id FROM Customer WHERE $All = 1 OR DeactivatedAt IS NULL;') {
            $access[$row.Id] = if ($Administered) { 'Admin' } elseif ($StepMaintained) { 'StepMaintainer' } else { 'Author' }
        }
        return $access
    }

    if ($Context.Roles.Count -eq 0) {
        return $access
    }

    $rows = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -CommandText 'SELECT r.CustomerId, r.Permission, r.RoleName, r.IdentityGroup, r.OwnerTeamId FROM CustomerRole r JOIN Customer c ON c.Id = r.CustomerId WHERE c.DeactivatedAt IS NULL;'

    # With Windows authentication PSU hands the app the user's group SIDs as roles but does not add the
    # roles mapped to them by claim, so the group's claim value grants the role as well as the role name.
    if ($null -eq $script:SqlWizardGroupClaimCache) {
        $script:SqlWizardGroupClaimCache = @{}
    }
    $now = [datetime]::UtcNow
    foreach ($row in $rows) {
        $granted = $Context.Roles -contains $row.RoleName
        if (-not $granted -and -not [string]::IsNullOrWhiteSpace($row.IdentityGroup)) {
            $cached = $script:SqlWizardGroupClaimCache[$row.IdentityGroup]
            if (-not $cached -or $cached.ExpiresAt -lt $now) {
                $claimValue = try {
                    (Resolve-SqlWizardGroupClaim -IdentityGroup $row.IdentityGroup).ClaimValue
                }
                catch {
                    # A group that no longer resolves grants nothing through its claim; the role name still does.
                    $null
                }
                $cached = @{ ClaimValue = $claimValue; ExpiresAt = $now.AddMinutes(15) }
                $script:SqlWizardGroupClaimCache[$row.IdentityGroup] = $cached
            }
            $granted = $cached.ClaimValue -and $Context.Roles -contains $cached.ClaimValue
        }
        if (-not $granted) {
            continue
        }
        if ($OwnerTeam) {
            if ($row.Permission -eq 'OwnerTeam') {
                $access[$row.CustomerId] = [string[]]@(@($access[$row.CustomerId]) + [string]$row.OwnerTeamId | Where-Object -FilterScript { $_ } | Select-Object -Unique)
            }
            continue
        }
        if ($row.Permission -eq 'OwnerTeam') {
            continue
        }
        if ($Administered) {
            if ($row.Permission -eq 'Admin') {
                $access[$row.CustomerId] = 'Admin'
            }
            continue
        }
        if ($StepMaintained) {
            if ($row.Permission -eq 'StepMaintainer') {
                $access[$row.CustomerId] = 'StepMaintainer'
            }
            continue
        }
        # Admin includes every Author right (plan P30); a step maintainer reads the customer (P35).
        $permission = switch ($row.Permission) {
            'Admin' { 'Author' }
            'StepMaintainer' { 'Read' }
            default { $row.Permission }
        }
        if ($permission -eq 'Author' -or -not $access.ContainsKey($row.CustomerId)) {
            $access[$row.CustomerId] = $permission
        }
    }

    $access
}
