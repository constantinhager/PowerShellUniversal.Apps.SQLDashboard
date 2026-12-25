function Rename-SqlWizardAppOwnerTeam {
    <#
    .SYNOPSIS
        Renames an owner team, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Renames the team and the
        execution modes the customer's profiles set for it (phase 2 plan
        P42). A team with a role gets the PSU role under the new name,
        <Customer>-OwnerTeam-<Team>, with the same group (P49): the new PSU
        role comes first and the old one goes last, so a failure leaves the
        team as it was. Needs the customer's Admin role or the PSU role
        Administrator.

    .PARAMETER Id
        ID of the team to rename.

    .PARAMETER Name
        New name of the team: 1 to 24 letters or digits.

    .EXAMPLE
        Rename-SqlWizardAppOwnerTeam -Id $team.Id -Name 'Directory'

        Renames the team to Directory.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("owner team $Id", "Rename to $($Name.Trim())")) {
        return
    }
    $team = Get-SqlWizardOwnerTeam -Context $context -Id $Id
    if (-not $team -or -not $team.RoleName -or $team.Name -ceq $Name.Trim()) {
        return Rename-SqlWizardOwnerTeam -Context $context -Id $Id -Name $Name.Trim() -Confirm:$false
    }

    # The role follows the name (plan P49).
    $newRoleName = "$($team.CustomerName)-OwnerTeam-$($Name.Trim())"
    if (Get-PSURole -Name $newRoleName -ErrorAction SilentlyContinue) {
        throw [System.InvalidOperationException]::new("The PSU role $newRoleName exists already. Remove it in PSU, then rename the team again.")
    }
    $claim = Resolve-SqlWizardGroupClaim -IdentityGroup $team.IdentityGroup
    $null = New-PSURole -Name $newRoleName -Description (Get-SqlWizardRoleDescription -Permission OwnerTeam -CustomerName $team.CustomerName -TeamName $Name.Trim()) -ClaimType $claim.ClaimType -ClaimValue $claim.ClaimValue
    try {
        $renamed = Rename-SqlWizardOwnerTeam -Context $context -Id $Id -Name $Name.Trim() -Confirm:$false
    }
    catch {
        $created = Get-PSURole -Name $newRoleName -ErrorAction SilentlyContinue
        if ($created) {
            Remove-PSURole -Id $created.Id -ErrorAction Continue
        }
        throw
    }
    $oldRole = Get-PSURole -Name $team.RoleName -ErrorAction SilentlyContinue
    if ($oldRole) {
        try {
            Remove-PSURole -Id $oldRole.Id -ErrorAction Stop
        }
        catch {
            Write-PSFMessage -Level Warning -Message "The old PSU role $($team.RoleName) of owner team $($team.Name) could not be removed: $($_.Exception.Message)" -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $Id; RoleName = $team.RoleName; UserName = $context.UserName }
        }
    }
    $renamed
}
