function Set-SqlWizardCustomerSoftwareManagedBy {
    <#
    .SYNOPSIS
        Sets who manages a customer's software: the MSP or the customer.

    .DESCRIPTION
        Writes Customer.SoftwareManagedBy (plan P31, P57). With Customer, the
        customer's Admin role sets the required SSMS version, the layout
        share, and its own tool archives on Customer > Software; with MSP, a
        PSU Administrator sets them on Administration > Software. Switching
        keeps every value. Only a PSU Administrator may switch, and only a
        customer with an Admin role can manage its own software.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Id
        ID of the customer whose software management changes.

    .PARAMETER ManagedBy
        MSP or Customer: who sets the customer's software values from now on.

    .EXAMPLE
        Set-SqlWizardCustomerSoftwareManagedBy -Context $context -Id $customer.Id -ManagedBy Customer

        Lets the customer's Admin role manage its software.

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
        [string]
        $Id,

        [Parameter(Mandatory)]
        [ValidateSet('MSP', 'Customer')]
        [string]
        $ManagedBy
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can decide who manages a customer''s software.')
    }
    $customer = Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer $Id was not found.")
    }
    if (-not $PSCmdlet.ShouldProcess($customer.Name, "Let the $ManagedBy manage the software")) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if ($ManagedBy -eq 'Customer') {
            $adminRoles = Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $Id } -CommandText "SELECT COUNT(*) FROM CustomerRole WHERE CustomerId = `$Id AND Permission = 'Admin';"
            if ([int]$adminRoles -eq 0) {
                throw [System.InvalidOperationException]::new("$($customer.Name) has no Admin role, so nobody could change its software. Name an Admin group under Edit groups first.")
            }
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; ManagedBy = $ManagedBy } -CommandText 'UPDATE Customer SET SoftwareManagedBy = $ManagedBy WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) let the $ManagedBy manage the software of $($customer.Name)." -Tag 'Customer', 'Software', 'Audit' -Data @{ CustomerId = $Id; ManagedBy = $ManagedBy; UserName = $Context.UserName }
    Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
}
