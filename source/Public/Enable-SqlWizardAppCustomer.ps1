function Enable-SqlWizardAppCustomer {
    <#
    .SYNOPSIS
        Reactivates a deactivated customer and recreates its PSU roles.

    .DESCRIPTION
        Called from the customer admin page by a signed-in PSU Administrator;
        the user comes from the app's $User and $Roles, never from a
        parameter. Recreates the customer's PSU roles from the roles recorded
        in the database, each mapped again to its identity group, with the
        administrator's own rights, then marks the customer active (plan P9,
        P15). Refuses when one of the roles exists in PSU already, and removes
        the roles it created when a later step fails, so the customer stays
        deactivated and nothing is left half done.

    .PARAMETER Id
        ID of the deactivated customer, as returned by
        Get-SqlWizardAppCustomer -IncludeDeactivated.

    .EXAMPLE
        Enable-SqlWizardAppCustomer -Id $customer.Id

        Recreates the Reader and Author roles in PSU and reactivates the customer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can reactivate customers.')
    }

    $customer = Get-SqlWizardCustomer -Context $context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$Id' was not found.")
    }
    if ($customer.Status -ne 'Deactivated') {
        throw [System.InvalidOperationException]::new("Customer $($customer.Name) is active already.")
    }

    # Resolve every group and check every name before the first PSU role is created.
    $customerRoles = @(Get-SqlWizardCustomerRole -Context $context -CustomerId $Id -IncludeDeactivated)
    $roles = foreach ($customerRole in $customerRoles) {
        if (Get-PSURole -Name $customerRole.RoleName -ErrorAction SilentlyContinue) {
            throw [System.InvalidOperationException]::new("The PSU role $($customerRole.RoleName) exists already. Remove it in PSU before reactivating customer $($customer.Name).")
        }
        [pscustomobject]@{
            RoleName   = $customerRole.RoleName
            Permission = $customerRole.Permission
            Claim      = Resolve-SqlWizardGroupClaim -IdentityGroup $customerRole.IdentityGroup
        }
    }

    if (-not $PSCmdlet.ShouldProcess($customer.Name, 'Reactivate customer and recreate its PSU roles')) {
        return
    }

    $createdRoles = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($role in $roles) {
            $verb = if ($role.Permission -eq 'Author') { 'run the wizard and generate packages for' } else { 'view the definitions and packages of' }
            $null = New-PSURole -Name $role.RoleName -Description "SQL Server install wizard: $verb customer $($customer.Name)." -ClaimType $role.Claim.ClaimType -ClaimValue $role.Claim.ClaimValue
            $createdRoles.Add($role.RoleName)
        }
        $customer = Set-SqlWizardCustomerState -Context $context -Id $Id -State Active -Confirm:$false
    }
    catch {
        $failure = $_
        foreach ($roleName in $createdRoles) {
            $created = Get-PSURole -Name $roleName -ErrorAction SilentlyContinue
            if ($created) {
                Remove-PSURole -Id $created.Id -ErrorAction Continue
            }
        }
        Write-PSFMessage -Level Warning -Message "Reactivating customer $($customer.Name) for $($context.UserName) failed; removed $($createdRoles.Count) PSU role(s) again: $($failure.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; UserName = $context.UserName }
        throw $failure
    }

    $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue $customerRoles -PassThru
}
