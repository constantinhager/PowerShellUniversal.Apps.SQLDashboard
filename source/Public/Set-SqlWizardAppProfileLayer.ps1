function Set-SqlWizardAppProfileLayer {
    <#
    .SYNOPSIS
        Renames a profile layer or moves it in the merge order, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Renames a layer, moves it one
        place up or down in the customer's merge order, or both (phase 2 plan
        P33). A later layer wins over an earlier one, so a move changes the
        values definitions get from their next saved version on. Needs the
        customer's Admin role or the PSU role Administrator (plan P30).

    .PARAMETER Id
        ID of the layer to change.

    .PARAMETER Name
        New name of the layer, unique within the customer.

    .PARAMETER Move
        Up moves the layer one place earlier, Down one place later.

    .EXAMPLE
        Set-SqlWizardAppProfileLayer -Id $layer.Id -Move Up

        Moves the layer one place earlier in the merge order.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter()]
        [string]
        $Name,

        [Parameter()]
        [ValidateSet('Up', 'Down')]
        [string]
        $Move
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $change = @{ Context = $context; Id = $Id }
    if ($PSBoundParameters.ContainsKey('Name')) {
        $change['Name'] = $Name.Trim()
    }
    if ($Move) {
        $change['Move'] = $Move
    }
    if (-not $PSCmdlet.ShouldProcess("profile layer $Id", 'Change profile layer')) {
        return
    }
    Set-SqlWizardProfileLayer @change -Confirm:$false
}
