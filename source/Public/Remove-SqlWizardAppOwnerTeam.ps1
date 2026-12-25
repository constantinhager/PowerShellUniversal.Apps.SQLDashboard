function Remove-SqlWizardAppOwnerTeam {
    <#
    .SYNOPSIS
        Removes an owner team, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Removes a team that no profile
        sets an execution mode for; otherwise the error names those profiles
        (phase 2 plan P42). Needs the customer's Admin role or the PSU role
        Administrator.

    .PARAMETER Id
        ID of the team to remove.

    .EXAMPLE
        Remove-SqlWizardAppOwnerTeam -Id $team.Id

        Removes the team.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Void])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("owner team $Id", 'Remove owner team')) {
        return
    }
    Remove-SqlWizardOwnerTeam -Context $context -Id $Id -Confirm:$false
}
