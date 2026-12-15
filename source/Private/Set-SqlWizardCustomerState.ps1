function Set-SqlWizardCustomerState {
    <#
    .SYNOPSIS
        Deactivates or reactivates a customer in the wizard database.

    .DESCRIPTION
        Records that a customer is deactivated, with the time and the
        Administrator who did it, or clears that record again (plan P15). A
        customer is never deleted: its definitions, versions, and packages stay.
        While a customer is deactivated, no customer role grants access to it.
        Only a PSU Administrator may call this. Setting the state the customer
        already has is refused.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of the customer to deactivate or reactivate.

    .PARAMETER State
        Active to reactivate the customer, Deactivated to deactivate it.

    .EXAMPLE
        Set-SqlWizardCustomerState -Context $adminContext -Id $customer.Id -State Deactivated

        Deactivates the customer, so its members lose access to its data.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateSet('Active', 'Deactivated')]
        [string]
        $State
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can deactivate or reactivate customers.')
    }

    $customer = Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$Id' was not found.")
    }
    if ($customer.Status -eq $State) {
        throw [System.InvalidOperationException]::new("Customer $($customer.Name) is $($State.ToLowerInvariant()) already.")
    }

    $action = if ($State -eq 'Deactivated') { 'Deactivate customer' } else { 'Reactivate customer' }
    if (-not $PSCmdlet.ShouldProcess($customer.Name, $action)) {
        return
    }

    $parameters = @{
        Id            = $Id
        DeactivatedAt = if ($State -eq 'Deactivated') { [datetime]::UtcNow.ToString('o') } else { $null }
        DeactivatedBy = if ($State -eq 'Deactivated') { $Context.UserName } else { $null }
    }
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter $parameters -CommandText 'UPDATE Customer SET DeactivatedAt = $DeactivatedAt, DeactivatedBy = $DeactivatedBy WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set customer $($customer.Name) to $State." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; UserName = $Context.UserName; State = $State }
    Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
}
