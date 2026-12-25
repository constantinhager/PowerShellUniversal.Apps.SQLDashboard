function Get-SqlWizardAppRequestCustomer {
    <#
    .SYNOPSIS
        Returns the customers whose prerequisite requests the signed-in user sees.

    .DESCRIPTION
        Called from the app's menu and Customer > Requests; the user comes
        from the app's $User and $Roles, never from a parameter. Lists each
        customer the user holds a customer role or an owner team role for,
        or every customer for an Administrator, with the user's teams and
        the number of open requests the user sees (phase 2 plan P22).

    .EXAMPLE
        Get-SqlWizardAppRequestCustomer

        Returns Lab with TeamNames AD for a member of Lab-OwnerTeam-AD.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardRequestCustomer -Context $context
}
