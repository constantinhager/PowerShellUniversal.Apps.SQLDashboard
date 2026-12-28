function Set-SqlWizardAppSoftwareManagedBy {
    <#
    .SYNOPSIS
        Sets who manages a customer's software, from Administration > Customers.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. With Customer, the customer's Admin role sets
        the required SSMS version, the layout share, and its own tool
        archives on Customer > Software; with MSP, an Administrator sets them
        on Administration > Software (plan P31, P57). Switching keeps every
        value.

    .PARAMETER CustomerId
        ID of the customer whose software management changes.

    .PARAMETER ManagedBy
        MSP or Customer: who sets the customer's software values from now on.

    .EXAMPLE
        Set-SqlWizardAppSoftwareManagedBy -CustomerId $customer.Id -ManagedBy Customer

        Hands the customer's software to its Admin role.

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
        [ValidateSet('MSP', 'Customer')]
        [string]
        $ManagedBy
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($CustomerId, "Let the $ManagedBy manage the software")) {
        return
    }
    Set-SqlWizardCustomerSoftwareManagedBy -Context $context -Id $CustomerId -ManagedBy $ManagedBy -Confirm:$false
}
