function Remove-SqlWizardAppProfileLayer {
    <#
    .SYNOPSIS
        Removes an empty profile layer, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Removes a layer that holds no
        profiles and closes the gap in the customer's merge order (phase 2
        plan P33); a layer with profiles is refused. Needs the customer's
        Admin role or the PSU role Administrator (plan P30).

    .PARAMETER Id
        ID of the layer to remove.

    .EXAMPLE
        Remove-SqlWizardAppProfileLayer -Id $layer.Id

        Removes the empty layer.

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
    if (-not $PSCmdlet.ShouldProcess("profile layer $Id", 'Remove profile layer')) {
        return
    }
    Remove-SqlWizardProfileLayer -Context $context -Id $Id -Confirm:$false
}
