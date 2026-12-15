function New-SqlWizardAppCustomer {
    <#
    .SYNOPSIS
        Adds a customer with its Reader and Author roles in PSU, for the admin page.

    .DESCRIPTION
        Called from the customer admin page by a signed-in PSU Administrator;
        the user comes from the app's $User and $Roles, never from a
        parameter. Creates the PSU roles <Name>-Reader and <Name>-Author,
        each mapped to its identity group, with New-PSURole and no connection
        parameters, so PSU runs the call with the administrator's own rights
        (plan P9, spike S1). Then records the customer and both roles in one
        database transaction. When a step fails, the PSU roles this call
        created are removed again, so nothing is left half done. Refuses a
        name whose roles already exist in PSU.

    .PARAMETER Name
        Customer name of 1 to 32 letters, digits, or hyphens, for example
        Contoso. It prefixes the PSU role names.

    .PARAMETER ReaderGroup
        Identity group whose members may view the customer's definitions and
        packages, as DOMAIN\Group or SID.

    .PARAMETER AuthorGroup
        Identity group whose members may also run the wizard, save, and
        generate packages, as DOMAIN\Group or SID.

    .EXAMPLE
        New-SqlWizardAppCustomer -Name 'Contoso' -ReaderGroup 'CONTOSO\SQL-Readers' -AuthorGroup 'CONTOSO\SQL-Authors'

        Creates the PSU roles Contoso-Reader and Contoso-Author and the customer Contoso.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [string]
        $ReaderGroup,

        [Parameter(Mandatory)]
        [string]
        $AuthorGroup
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can add customers.')
    }

    $nameError = Test-SqlWizardValue -Kind CustomerName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new($nameError)
    }

    $roles = foreach ($entry in @(@{ Permission = 'Read'; Suffix = 'Reader'; Group = $ReaderGroup }, @{ Permission = 'Author'; Suffix = 'Author'; Group = $AuthorGroup })) {
        if ([string]::IsNullOrWhiteSpace($entry.Group)) {
            throw [System.ArgumentException]::new("Enter the identity group of the $($entry.Suffix) role.")
        }
        $claim = Resolve-SqlWizardGroupClaim -IdentityGroup $entry.Group
        [pscustomobject]@{
            RoleName      = "$Name-$($entry.Suffix)"
            Permission    = $entry.Permission
            IdentityGroup = $entry.Group.Trim()
            Claim         = $claim
        }
    }

    foreach ($role in $roles) {
        if (Get-PSURole -Name $role.RoleName -ErrorAction SilentlyContinue) {
            throw [System.InvalidOperationException]::new("The PSU role $($role.RoleName) exists already. Choose another customer name or remove the role in PSU.")
        }
    }

    if (-not $PSCmdlet.ShouldProcess($Name, 'Add customer with Reader and Author roles in PSU')) {
        return
    }

    $createdRoles = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($role in $roles) {
            $verb = if ($role.Permission -eq 'Author') { 'run the wizard and generate packages for' } else { 'view the definitions and packages of' }
            $null = New-PSURole -Name $role.RoleName -Description "SQL Server install wizard: $verb customer $Name." -ClaimType $role.Claim.ClaimType -ClaimValue $role.Claim.ClaimValue
            $createdRoles.Add($role.RoleName)
        }

        $roleRecords = foreach ($role in $roles) {
            @{ RoleName = $role.RoleName; Permission = $role.Permission; IdentityGroup = $role.IdentityGroup }
        }
        $customer = New-SqlWizardCustomer -Context $context -Name $Name -Role @($roleRecords) -Confirm:$false
    }
    catch {
        $failure = $_
        foreach ($roleName in $createdRoles) {
            $created = Get-PSURole -Name $roleName -ErrorAction SilentlyContinue
            if ($created) {
                Remove-PSURole -Id $created.Id -ErrorAction Continue
            }
        }
        Write-PSFMessage -Level Warning -Message "Adding customer $Name for $($context.UserName) failed; removed $($createdRoles.Count) PSU role(s) again: $($failure.Exception.Message)" -Tag 'Customer', 'Audit' -Data @{ Name = $Name; UserName = $context.UserName }
        throw $failure
    }

    $customer | Add-Member -NotePropertyName 'Roles' -NotePropertyValue @(Get-SqlWizardCustomerRole -Context $context -CustomerId $customer.Id) -PassThru
}
