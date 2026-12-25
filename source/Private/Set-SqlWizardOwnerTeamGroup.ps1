function Set-SqlWizardOwnerTeamGroup {
    <#
    .SYNOPSIS
        Sets or clears the identity group of an owner team's role.

    .DESCRIPTION
        Stores the identity group of an owner team (phase 2 plan P49) as a
        customer role with the permission OwnerTeam, named
        <Customer>-OwnerTeam-<Team>. A new group adds the role record, a
        changed one updates it, and an empty group removes it, so the team's
        requests are then only in the package. The record decides what the
        team's members see; Set-SqlWizardAppOwnerTeamGroup keeps the PSU role
        in step. Needs the customer's Admin role or the PSU role
        Administrator. Returns the role record as it was before, or nothing
        when the team had none, so the caller can put it back.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the owner team whose identity group is set or cleared.

    .PARAMETER IdentityGroup
        Windows group as DOMAIN\Group or SID; empty removes the team's role.

    .EXAMPLE
        Set-SqlWizardOwnerTeamGroup -Context $context -Id $team.Id -IdentityGroup 'SQLWIZARD\AD-SqlServiceAccounts' -Confirm:$false

        Maps the role Lab-OwnerTeam-AD to the group and returns the earlier record.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [ValidateLength(0, 256)]
        [string]
        $IdentityGroup
    )

    $IdentityGroup = $IdentityGroup.Trim()
    if (-not $PSCmdlet.ShouldProcess($Id, $(if ($IdentityGroup) { "Map the owner team's role to $IdentityGroup" } else { "Remove the owner team's role" }))) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $team = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT t.Id, t.CustomerId, t.Name, c.Name AS CustomerName FROM OwnerTeam t JOIN Customer c ON c.Id = t.CustomerId WHERE t.Id = $Id;'
        if (-not $team -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $team.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Owner team '$Id' was not found, or its customer is deactivated.")
        }
        $previous = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT Id, CustomerId, RoleName, Permission, IdentityGroup, OwnerTeamId FROM CustomerRole WHERE OwnerTeamId = $Id;'
        if ($previous -and $IdentityGroup -eq $previous.IdentityGroup) {
            return [pscustomobject]@{ PSTypeName = 'SqlWizard.CustomerRole'; Id = $previous.Id; CustomerId = $previous.CustomerId; RoleName = $previous.RoleName; Permission = $previous.Permission; IdentityGroup = $previous.IdentityGroup; OwnerTeamId = $previous.OwnerTeamId }
        }
        if (-not $previous -and -not $IdentityGroup) {
            return
        }
        if (-not $IdentityGroup) {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id } -CommandText 'DELETE FROM CustomerRole WHERE OwnerTeamId = $Id;'
        }
        elseif ($previous) {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; IdentityGroup = $IdentityGroup } -CommandText 'UPDATE CustomerRole SET IdentityGroup = $IdentityGroup WHERE OwnerTeamId = $Id;'
        }
        else {
            $roleName = "$($team.CustomerName)-OwnerTeam-$($team.Name)"
            if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ RoleName = $roleName } -CommandText 'SELECT COUNT(*) FROM CustomerRole WHERE RoleName = $RoleName;') -gt 0) {
                throw [System.InvalidOperationException]::new("A customer role named $roleName exists already.")
            }
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO CustomerRole (Id, CustomerId, RoleName, Permission, IdentityGroup, OwnerTeamId) VALUES ($RoleId, $CustomerId, $RoleName, ''OwnerTeam'', $IdentityGroup, $Id);' -Parameter @{
                RoleId        = [guid]::NewGuid().ToString()
                CustomerId    = $team.CustomerId
                RoleName      = $roleName
                IdentityGroup = $IdentityGroup
                Id            = $Id
            }
        }
    }
    finally {
        $connection.Dispose()
    }

    $change = if ($IdentityGroup) { "mapped the role of owner team $($team.Name) to $IdentityGroup" } else { "removed the role of owner team $($team.Name)" }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) $change." -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $Id; CustomerId = $team.CustomerId; IdentityGroup = $IdentityGroup; UserName = $Context.UserName }
    if ($previous) {
        [pscustomobject]@{ PSTypeName = 'SqlWizard.CustomerRole'; Id = $previous.Id; CustomerId = $previous.CustomerId; RoleName = $previous.RoleName; Permission = $previous.Permission; IdentityGroup = $previous.IdentityGroup; OwnerTeamId = $previous.OwnerTeamId }
    }
}
