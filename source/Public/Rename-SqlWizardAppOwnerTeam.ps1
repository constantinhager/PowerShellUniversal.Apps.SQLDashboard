function Rename-SqlWizardAppOwnerTeam {
    <#
    .SYNOPSIS
        Renames an owner team, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Renames the team and the
        execution modes the customer's profiles set for it (phase 2 plan
        P42). Needs the customer's Admin role or the PSU role Administrator.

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
    Rename-SqlWizardOwnerTeam -Context $context -Id $Id -Name $Name.Trim() -Confirm:$false
}
