function Set-SqlWizardAppCustomer {
    <#
    .SYNOPSIS
        Maps a customer's Reader, Author, Admin, or StepMaintainer role to another identity group, for the admin page.

    .DESCRIPTION
        Called from the customer admin page by a signed-in PSU Administrator;
        the user comes from the app's $User and $Roles, never from a
        parameter. PSU has no command to change a role, so for an active
        customer each changed role is removed and created again with the same
        name, description, and the claim of the new group. Then the new group
        is recorded in the database. When a step fails, the roles this call
        replaced get their old claim back, so nothing is left half done. For
        a deactivated customer only the record changes; reactivating creates
        the roles with the new group. A group equal to the current one is
        left alone. An Admin group for a customer without an Admin role
        adds the role <Customer>-Admin (plan P30), and a step maintainer
        group for a customer without that role adds
        <Customer>-StepMaintainer (plan P35); both need an active customer.

    .PARAMETER Id
        ID of the customer, as Get-SqlWizardAppCustomer returns it.

    .PARAMETER ReaderGroup
        New identity group of the <Customer>-Reader role, as DOMAIN\Group or SID.

    .PARAMETER AuthorGroup
        New identity group of the <Customer>-Author role, as DOMAIN\Group or SID.

    .PARAMETER AdminGroup
        Identity group of the optional <Customer>-Admin role, as DOMAIN\Group
        or SID. Adds the role when the customer has none yet.

    .PARAMETER StepMaintainerGroup
        Identity group of the optional <Customer>-StepMaintainer role, as
        DOMAIN\Group or SID. Adds the role when the customer has none yet.

    .EXAMPLE
        Set-SqlWizardAppCustomer -Id $customer.Id -ReaderGroup 'CONTOSO\SQL-Readers'

        Maps the Reader role of the customer to the group CONTOSO\SQL-Readers.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter()]
        [string]
        $ReaderGroup,

        [Parameter()]
        [string]
        $AuthorGroup,

        [Parameter()]
        [string]
        $AdminGroup,

        [Parameter()]
        [string]
        $StepMaintainerGroup
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change customers.')
    }

    $customer = Get-SqlWizardCustomer -Context $context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$Id' was not found.")
    }

    $requested = foreach ($entry in @(@{ Permission = 'Read'; Suffix = 'Reader'; Name = 'ReaderGroup'; Group = $ReaderGroup }, @{ Permission = 'Author'; Suffix = 'Author'; Name = 'AuthorGroup'; Group = $AuthorGroup }, @{ Permission = 'Admin'; Suffix = 'Admin'; Name = 'AdminGroup'; Group = $AdminGroup }, @{ Permission = 'StepMaintainer'; Suffix = 'StepMaintainer'; Name = 'StepMaintainerGroup'; Group = $StepMaintainerGroup })) {
        if ($PSBoundParameters.ContainsKey($entry.Name)) {
            if ([string]::IsNullOrWhiteSpace($entry.Group)) {
                throw [System.ArgumentException]::new("Enter the identity group of the $($entry.Suffix) role.")
            }
            $entry
        }
    }
    if (-not $requested) {
        throw [System.ArgumentException]::new('Enter a new Reader, Author, Admin, or step maintainer group.')
    }

    # Resolve every new group before the first PSU role is touched.
    $customerRoles = @(Get-SqlWizardCustomerRole -Context $context -CustomerId $Id -IncludeDeactivated)
    $changes = foreach ($entry in $requested) {
        $customerRole = $customerRoles | Where-Object -Property Permission -EQ $entry.Permission | Select-Object -First 1
        $newGroup = $entry.Group.Trim()
        $isNew = $false
        if (-not $customerRole) {
            # Only the optional roles can be added later.
            if ($entry.Permission -notin 'Admin', 'StepMaintainer') {
                throw [System.InvalidOperationException]::new("Customer $($customer.Name) has no $($entry.Suffix) role.")
            }
            if ($customer.Status -ne 'Active') {
                throw [System.InvalidOperationException]::new("Customer $($customer.Name) is deactivated. Reactivate it before you add its $($entry.Suffix) role.")
            }
            $roleName = "$($customer.Name)-$($entry.Suffix)"
            if (Get-PSURole -Name $roleName -ErrorAction SilentlyContinue) {
                throw [System.InvalidOperationException]::new("The PSU role $roleName exists already. Remove it in PSU, then add the $($entry.Suffix) group again.")
            }
            $customerRole = [pscustomobject]@{ Id = $null; RoleName = $roleName; Permission = $entry.Permission; IdentityGroup = '' }
            $isNew = $true
        }
        elseif ($newGroup -eq $customerRole.IdentityGroup) {
            continue
        }
        [pscustomobject]@{
            Role     = $customerRole
            NewGroup = $newGroup
            Claim    = Resolve-SqlWizardGroupClaim -IdentityGroup $newGroup
            IsNew    = $isNew
        }
    }

    if (-not $changes) {
        return $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue $customerRoles -PassThru
    }

    $summary = @($changes | ForEach-Object -Process { "$($_.Role.RoleName) to $($_.NewGroup)" }) -join ', '
    if (-not $PSCmdlet.ShouldProcess($customer.Name, "Map $summary")) {
        return
    }

    # Each replaced PSU role with what it takes to create it again as it was.
    $replaced = [System.Collections.Generic.List[object]]::new()
    $existingChanges = @($changes | Where-Object -Property IsNew -EQ $false)
    $newRoles = @($changes | Where-Object -Property IsNew -EQ $true)
    $createdRoleNames = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($change in $newRoles) {
            $null = New-PSURole -Name $change.Role.RoleName -Description (Get-SqlWizardRoleDescription -Permission $change.Role.Permission -CustomerName $customer.Name) -ClaimType $change.Claim.ClaimType -ClaimValue $change.Claim.ClaimValue
            $createdRoleNames.Add($change.Role.RoleName)
        }
        if ($customer.Status -eq 'Active') {
            foreach ($change in $existingChanges) {
                $roleName = $change.Role.RoleName
                $oldRole = Get-PSURole -Name $roleName -ErrorAction SilentlyContinue
                $description = if ($oldRole -and $oldRole.Description) { [string]$oldRole.Description } else { Get-SqlWizardRoleDescription -Permission $change.Role.Permission -CustomerName $customer.Name }
                if ($oldRole) {
                    Remove-PSURole -Id $oldRole.Id -ErrorAction Stop
                }
                $replaced.Add([pscustomobject]@{ RoleName = $roleName; OldRole = $oldRole; OldGroup = $change.Role.IdentityGroup; Description = $description })
                $null = New-PSURole -Name $roleName -Description $description -ClaimType $change.Claim.ClaimType -ClaimValue $change.Claim.ClaimValue
            }
        }
        foreach ($change in $existingChanges) {
            $null = Set-SqlWizardCustomerRole -Context $context -Id $change.Role.Id -IdentityGroup $change.NewGroup -Confirm:$false
        }
        # The new role's record comes last, so a failure leaves no record to take back.
        foreach ($change in $newRoles) {
            $null = Add-SqlWizardCustomerRole -Context $context -CustomerId $Id -RoleName $change.Role.RoleName -Permission $change.Role.Permission -IdentityGroup $change.NewGroup
        }
    }
    catch {
        $failure = $_
        foreach ($roleName in $createdRoleNames) {
            $created = Get-PSURole -Name $roleName -ErrorAction SilentlyContinue
            if ($created) {
                Remove-PSURole -Id $created.Id -ErrorAction Continue
            }
        }
        $restored = 0
        foreach ($entry in $replaced) {
            try {
                $current = Get-PSURole -Name $entry.RoleName -ErrorAction SilentlyContinue
                if ($current) {
                    Remove-PSURole -Id $current.Id -ErrorAction Stop
                }
                if ($entry.OldRole) {
                    $oldClaim = if ($entry.OldRole.ClaimType -and $entry.OldRole.ClaimValue) {
                        [pscustomobject]@{ ClaimType = $entry.OldRole.ClaimType; ClaimValue = $entry.OldRole.ClaimValue }
                    }
                    else {
                        Resolve-SqlWizardGroupClaim -IdentityGroup $entry.OldGroup
                    }
                    $null = New-PSURole -Name $entry.RoleName -Description $entry.Description -ClaimType $oldClaim.ClaimType -ClaimValue $oldClaim.ClaimValue
                }
                $restored++
            }
            catch {
                Write-PSFMessage -Level Warning -Message "The PSU role $($entry.RoleName) of customer $($customer.Name) could not be restored to $($entry.OldGroup): $($_.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; RoleName = $entry.RoleName; UserName = $context.UserName }
            }
        }
        foreach ($change in $existingChanges) {
            # A record already changed goes back too.
            try {
                $null = Set-SqlWizardCustomerRole -Context $context -Id $change.Role.Id -IdentityGroup $change.Role.IdentityGroup -Confirm:$false
            }
            catch {
                Write-PSFMessage -Level Warning -Message "The record of role $($change.Role.RoleName) could not be set back to $($change.Role.IdentityGroup): $($_.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; RoleName = $change.Role.RoleName; UserName = $context.UserName }
            }
        }
        Write-PSFMessage -Level Warning -Message "Changing the groups of customer $($customer.Name) for $($context.UserName) failed; restored $restored of $($replaced.Count) PSU role(s): $($failure.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; UserName = $context.UserName }
        throw $failure
    }

    Write-PSFMessage -Level Verbose -Message "$($context.UserName) mapped for customer $($customer.Name): $summary." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; UserName = $context.UserName }
    $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue @(Get-SqlWizardCustomerRole -Context $context -CustomerId $Id -IncludeDeactivated) -PassThru
}
