function Disable-SqlWizardAppCustomer {
    <#
    .SYNOPSIS
        Deactivates a customer and removes its PSU roles, for the admin page.

    .DESCRIPTION
        Called from the customer admin page by a signed-in PSU Administrator;
        the user comes from the app's $User and $Roles, never from a
        parameter. Marks the customer deactivated first, so no customer role
        grants access to it any more, then removes its PSU roles with the
        administrator's own rights (plan P9, P15). The customer's data stays;
        Enable-SqlWizardAppCustomer reactivates it. When a PSU role cannot be
        removed, the customer stays deactivated and the error names the role
        to remove by hand.

    .PARAMETER Id
        ID of the customer to deactivate, as returned by
        Get-SqlWizardAppCustomer.

    .EXAMPLE
        Disable-SqlWizardAppCustomer -Id $customer.Id

        Deactivates the customer and removes its Reader and Author roles in PSU.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can deactivate customers.')
    }

    $customer = Get-SqlWizardCustomer -Context $context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$Id' was not found.")
    }

    if (-not $PSCmdlet.ShouldProcess($customer.Name, 'Deactivate customer and remove its PSU roles')) {
        return
    }

    $customerRoles = @(Get-SqlWizardCustomerRole -Context $context -CustomerId $Id -IncludeDeactivated)
    $customer = Set-SqlWizardCustomerState -Context $context -Id $Id -State Deactivated -Confirm:$false

    $failedRoles = foreach ($customerRole in $customerRoles) {
        try {
            $psuRole = Get-PSURole -Name $customerRole.RoleName -ErrorAction SilentlyContinue
            if ($psuRole) {
                Remove-PSURole -Id $psuRole.Id -ErrorAction Stop
            }
        }
        catch {
            Write-PSFMessage -Level Warning -Message "Customer $($customer.Name) is deactivated, but its PSU role $($customerRole.RoleName) could not be removed: $($_.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; RoleName = $customerRole.RoleName; UserName = $context.UserName }
            $customerRole.RoleName
        }
    }
    if ($failedRoles) {
        throw [System.InvalidOperationException]::new("Customer $($customer.Name) is deactivated and its members have no access, but these PSU roles could not be removed: $(@($failedRoles) -join ', '). Remove them in PSU.")
    }

    $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue $customerRoles -PassThru
}
