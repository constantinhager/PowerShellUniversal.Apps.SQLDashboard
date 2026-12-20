function Remove-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Removes a profile that no install definition uses, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Removes a profile of a customer's
        layer (phase 2 plan P33). While install definitions use it the
        removal is refused, and the message names them. Needs the customer's
        Admin role or the PSU role Administrator (plan P30).

    .PARAMETER Id
        ID of the profile to remove.

    .EXAMPLE
        Remove-SqlWizardAppProfile -Id $profile.Id

        Removes the profile, or explains which definitions still use it.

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
    if (-not $PSCmdlet.ShouldProcess("profile $Id", 'Remove profile')) {
        return
    }
    Remove-SqlWizardProfile -Context $context -Id $Id -Confirm:$false
}
