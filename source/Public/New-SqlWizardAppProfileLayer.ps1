function New-SqlWizardAppProfileLayer {
    <#
    .SYNOPSIS
        Adds a profile layer to a customer, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Adds a layer, such as Environment,
        Application, or Site, at the end of the customer's merge order, so it
        wins over the layers before it (phase 2 plan P33). Needs the
        customer's Admin role or the PSU role Administrator (plan P30).

    .PARAMETER CustomerId
        ID of the customer that gets the layer.

    .PARAMETER Name
        Name of the layer: 1 to 32 letters, digits, or hyphens, for example
        Application.

    .EXAMPLE
        New-SqlWizardAppProfileLayer -CustomerId $customer.Id -Name 'Application'

        Adds the layer Application after the customer's other layers.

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
    if (-not $PSCmdlet.ShouldProcess($Name.Trim(), 'Add profile layer')) {
        return
    }
    New-SqlWizardProfileLayer -Context $context -CustomerId $CustomerId -Name $Name.Trim() -Confirm:$false
}
