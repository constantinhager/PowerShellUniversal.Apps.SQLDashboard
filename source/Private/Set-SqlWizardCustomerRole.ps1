function Set-SqlWizardCustomerRole {
    <#
    .SYNOPSIS
        Records a new identity group for a PSU role of a customer.

    .DESCRIPTION
        Updates the IdentityGroup column of one row in the CustomerRole table.
        The role name and the permission stay; they decide what the role grants.
        Works for active and deactivated customers, so a deactivated customer
        gets its roles back with the new group when it is reactivated. Only a
        caller with the PSU role Administrator may change customer roles.
        Mapping the PSU role itself to the new group is the admin page's job.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Id
        ID of the customer role, as Get-SqlWizardCustomerRole returns it.

    .PARAMETER IdentityGroup
        Identity group the PSU role is now mapped to, for example an AD group
        name, as DOMAIN\Group or SID.

    .EXAMPLE
        Set-SqlWizardCustomerRole -Context $context -Id $role.Id -IdentityGroup 'LAB\Contoso-Readers'

        Records that the role is now mapped to the group LAB\Contoso-Readers.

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
        [ValidateLength(1, 256)]
        [string]
        $IdentityGroup
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change customer roles.')
    }

    $role = Get-SqlWizardCustomerRole -Context $Context -IncludeDeactivated | Where-Object -Property Id -EQ $Id
    if (-not $role) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer role '$Id' was not found.")
    }

    if (-not $PSCmdlet.ShouldProcess($role.RoleName, "Map to identity group $IdentityGroup")) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; IdentityGroup = $IdentityGroup } -CommandText 'UPDATE CustomerRole SET IdentityGroup = $IdentityGroup WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) mapped role $($role.RoleName) from $($role.IdentityGroup) to $IdentityGroup." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $role.CustomerId; RoleName = $role.RoleName; OldGroup = $role.IdentityGroup; NewGroup = $IdentityGroup; UserName = $Context.UserName }
    $role.IdentityGroup = $IdentityGroup
    $role
}
