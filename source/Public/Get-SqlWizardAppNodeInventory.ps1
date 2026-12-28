function Get-SqlWizardAppNodeInventory {
    <#
    .SYNOPSIS
        Returns the node inventories the signed-in user may read.

    .DESCRIPTION
        Called from Customer > Inventory and the start page (phase 2 plan
        P56); the user comes from the app's $User and $Roles, never from a
        parameter. Returns per node the newest inventory with its SSMS flag
        against the version required today, or with -History every inventory
        of one node. A customer the user has no role for gives no rows.

    .PARAMETER CustomerId
        Only this customer; every customer the user may read when omitted.

    .PARAMETER ComputerName
        Only the node with this computer name, case ignored.

    .PARAMETER History
        Returns every stored inventory of the node, newest first.

    .EXAMPLE
        Get-SqlWizardAppNodeInventory -CustomerId $customer.Id

        Returns the newest inventory of each node of the customer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $CustomerId,

        [Parameter()]
        [string]
        $ComputerName,

        [Parameter()]
        [switch]
        $History
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardNodeInventory -Context $context -CustomerId $CustomerId -ComputerName $ComputerName -History:$History
}
