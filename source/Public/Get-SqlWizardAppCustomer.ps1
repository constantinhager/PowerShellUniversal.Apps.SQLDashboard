function Get-SqlWizardAppCustomer {
    <#
    .SYNOPSIS
        Returns the customers the signed-in PSU user may see, with their roles.

    .DESCRIPTION
        Called from the app's pages; the user comes from the app's $User and
        $Roles, never from a parameter. Returns every customer the user holds
        a customer role for, or all customers for an Administrator, each with
        the user's permission and the PSU roles recorded for it. A user
        without any customer role gets nothing.

    .EXAMPLE
        Get-SqlWizardAppCustomer

        Returns the customers of the signed-in user.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $roles = @(Get-SqlWizardCustomerRole -Context $context)

    foreach ($customer in Get-SqlWizardCustomer -Context $context) {
        $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue @($roles | Where-Object -FilterScript { $_.CustomerId -eq $customer.Id }) -PassThru
    }
}
