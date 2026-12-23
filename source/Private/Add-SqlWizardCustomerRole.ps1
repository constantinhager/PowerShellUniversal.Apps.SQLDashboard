function Add-SqlWizardCustomerRole {
    <#
    .SYNOPSIS
        Records a PSU role that grants access to one customer.

    .DESCRIPTION
        Inserts a row into the CustomerRole table that maps a PSU role name to a
        customer, a permission, and the identity group the role is mapped to.
        The data access layer grants a caller who holds that PSU role the
        permission on the customer. Only a caller with the PSU role
        Administrator may add customer roles. Creating the role in PSU itself is
        the admin page's job.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER CustomerId
        ID of the customer the role grants access to.

    .PARAMETER RoleName
        Name of the PSU role, for example Contoso-Author. Role names are unique
        across all customers.

    .PARAMETER Permission
        Permission the role grants: Read to view and download, Author to also
        create, save, clone, and generate, Admin to also change the
        customer's profiles (plan P30).

    .PARAMETER IdentityGroup
        Identity group the PSU role is mapped to, for example an AD group name,
        shown on the admin page.

    .EXAMPLE
        Add-SqlWizardCustomerRole -Context $adminContext -CustomerId $customer.Id -RoleName 'Contoso-Author' -Permission Author -IdentityGroup 'CONTOSO\SQL-Authors'

        Grants members of the PSU role Contoso-Author the Author permission on Contoso.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [ValidateLength(1, 128)]
        [string]
        $RoleName,

        [Parameter(Mandatory)]
        [ValidateSet('Read', 'Author', 'Admin', 'StepMaintainer')]
        [string]
        $Permission,

        [Parameter(Mandatory)]
        [ValidateLength(1, 256)]
        [string]
        $IdentityGroup
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can add customer roles.')
    }

    $roleId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $CustomerId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$CustomerId' was not found.")
        }

        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO CustomerRole (Id, CustomerId, RoleName, Permission, IdentityGroup) VALUES ($Id, $CustomerId, $RoleName, $Permission, $IdentityGroup);' -Parameter @{
            Id            = $roleId
            CustomerId    = $CustomerId
            RoleName      = $RoleName
            Permission    = $Permission
            IdentityGroup = $IdentityGroup
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) granted $Permission on customer $CustomerId to role $RoleName ($IdentityGroup)." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $CustomerId; RoleName = $RoleName; Permission = $Permission; UserName = $Context.UserName }
    [pscustomobject]@{
        PSTypeName    = 'SqlWizard.CustomerRole'
        Id            = $roleId
        CustomerId    = $CustomerId
        RoleName      = $RoleName
        Permission    = $Permission
        IdentityGroup = $IdentityGroup
    }
}
