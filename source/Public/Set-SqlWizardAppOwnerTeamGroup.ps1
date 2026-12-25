function Set-SqlWizardAppOwnerTeamGroup {
    <#
    .SYNOPSIS
        Maps an owner team's PSU role to an identity group, or removes it.

    .DESCRIPTION
        Sets the identity group of an owner team for the card Owner teams of
        Customer > Profiles (phase 2 plan P49): it stores the role record
        <Customer>-OwnerTeam-<Team> with Set-SqlWizardOwnerTeamGroup and
        creates the PSU role mapped to the group's claim, replacing the PSU
        role when the group changes. An empty group removes the record and the
        PSU role. The group is resolved before anything changes; when PSU
        refuses the role, the record is put back. Members of the role see the
        team's requests under Customer > Requests. Needs the customer's Admin
        role or the PSU role Administrator.

    .PARAMETER Id
        ID of the owner team, as Get-SqlWizardAppOwnerTeam returns it.

    .PARAMETER IdentityGroup
        Windows group as DOMAIN\Group or SID; empty removes the team's role.

    .EXAMPLE
        Set-SqlWizardAppOwnerTeamGroup -Id $team.Id -IdentityGroup 'SQLWIZARD\AD-SqlServiceAccounts' -Confirm:$false

        Creates the PSU role Lab-OwnerTeam-AD for the group and returns the team.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $IdentityGroup
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $IdentityGroup = $IdentityGroup.Trim()
    $team = Get-SqlWizardOwnerTeam -Context $context -Id $Id
    if (-not $team) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Owner team '$Id' was not found, or its customer is deactivated.")
    }
    if ($IdentityGroup -eq $team.IdentityGroup) {
        return $team
    }

    # Resolve the group and check the PSU role name before the first change.
    $claim = if ($IdentityGroup) { Resolve-SqlWizardGroupClaim -IdentityGroup $IdentityGroup }
    $roleName = if ($team.RoleName) { $team.RoleName } else { "$($team.CustomerName)-OwnerTeam-$($team.Name)" }
    if (-not $team.RoleName -and (Get-PSURole -Name $roleName -ErrorAction SilentlyContinue)) {
        throw [System.InvalidOperationException]::new("The PSU role $roleName exists already. Remove it in PSU, then set the group again.")
    }
    if (-not $PSCmdlet.ShouldProcess($roleName, $(if ($IdentityGroup) { "Map to $IdentityGroup" } else { 'Remove' }))) {
        return
    }

    $previous = Set-SqlWizardOwnerTeamGroup -Context $context -Id $Id -IdentityGroup $IdentityGroup -Confirm:$false
    $oldRole = Get-PSURole -Name $roleName -ErrorAction SilentlyContinue
    try {
        if ($oldRole) {
            Remove-PSURole -Id $oldRole.Id -ErrorAction Stop
        }
        if ($claim) {
            $null = New-PSURole -Name $roleName -Description (Get-SqlWizardRoleDescription -Permission OwnerTeam -CustomerName $team.CustomerName -TeamName $team.Name) -ClaimType $claim.ClaimType -ClaimValue $claim.ClaimValue
        }
    }
    catch {
        $failure = $_
        try {
            $null = Set-SqlWizardOwnerTeamGroup -Context $context -Id $Id -IdentityGroup $(if ($previous) { $previous.IdentityGroup } else { '' }) -Confirm:$false
            if ($oldRole -and -not (Get-PSURole -Name $roleName -ErrorAction SilentlyContinue)) {
                $null = New-PSURole -Name $roleName -Description $oldRole.Description -ClaimType $oldRole.ClaimType -ClaimValue $oldRole.ClaimValue
            }
        }
        catch {
            Write-PSFMessage -Level Warning -Message "The role $roleName of owner team $($team.Name) could not be put back: $($_.Exception.Message)" -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $Id; RoleName = $roleName; UserName = $context.UserName }
        }
        throw $failure
    }

    Get-SqlWizardOwnerTeam -Context $context -Id $Id
}
