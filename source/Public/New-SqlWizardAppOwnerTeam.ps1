function New-SqlWizardAppOwnerTeam {
    <#
    .SYNOPSIS
        Adds an owner team to a customer, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Adds a team that owns a part of
        the install, for example AD, so the customer's profiles can set its
        execution mode (phase 2 plan P42). Needs the customer's Admin role or
        the PSU role Administrator.

    .PARAMETER CustomerId
        ID of the customer that gets the team.

    .PARAMETER Name
        Name of the team as the steps name it: 1 to 24 letters or digits.

    .EXAMPLE
        New-SqlWizardAppOwnerTeam -CustomerId $customer.Id -Name 'AD'

        Adds the owner team AD.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($Name.Trim(), 'Add owner team')) {
        return
    }
    New-SqlWizardOwnerTeam -Context $context -CustomerId $CustomerId -Name $Name.Trim() -Confirm:$false
}
