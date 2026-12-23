function New-SqlWizardCustomer {
    <#
    .SYNOPSIS
        Adds a customer, the tenancy boundary of the wizard data.

    .DESCRIPTION
        Inserts a customer with a new GUID and returns it. Only a caller with
        the PSU role Administrator may add customers. Customer names are unique,
        without regard to case, because they prefix the customer's PSU role
        names. Customer roles given with -Role are inserted in the same
        transaction, so a failure leaves neither the customer nor any role.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Name
        Unique customer name of 1 to 32 letters, digits, or hyphens, for
        example Contoso. It becomes the prefix of the customer's PSU roles,
        such as Contoso-Author.

    .PARAMETER Role
        Customer roles to record with the customer, each a hashtable with
        RoleName, Permission (Read, Author, or Admin), and IdentityGroup.

    .EXAMPLE
        New-SqlWizardCustomer -Context $adminContext -Name 'Contoso'

        Adds the customer Contoso.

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
        [ValidateScript({ -not (Test-SqlWizardValue -Kind CustomerName -Value $_) })]
        [string]
        $Name,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary[]]
        $Role = @()
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can add customers.')
    }

    foreach ($customerRole in $Role) {
        if ($customerRole['Permission'] -cnotin 'Read', 'Author', 'Admin', 'StepMaintainer' -or [string]::IsNullOrWhiteSpace($customerRole['RoleName']) -or [string]::IsNullOrWhiteSpace($customerRole['IdentityGroup'])) {
            throw [System.ArgumentException]::new('Every customer role needs a RoleName, a Permission of Read, Author, Admin, or StepMaintainer, and an IdentityGroup.')
        }
    }

    if (-not $PSCmdlet.ShouldProcess($Name, 'Add customer')) {
        return
    }

    $customerId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO Customer (Id, Name, CreatedAt, CreatedBy) VALUES ($Id, $Name, $CreatedAt, $CreatedBy);' -Parameter @{
                Id        = $customerId
                Name      = $Name
                CreatedAt = [datetime]::UtcNow.ToString('o')
                CreatedBy = $Context.UserName
            }
            foreach ($customerRole in $Role) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO CustomerRole (Id, CustomerId, RoleName, Permission, IdentityGroup) VALUES ($Id, $CustomerId, $RoleName, $Permission, $IdentityGroup);' -Parameter @{
                    Id            = [guid]::NewGuid().ToString()
                    CustomerId    = $customerId
                    RoleName      = [string]$customerRole['RoleName']
                    Permission    = [string]$customerRole['Permission']
                    IdentityGroup = [string]$customerRole['IdentityGroup']
                }
            }
            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added customer $Name with $($Role.Count) role(s)." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $customerId; UserName = $Context.UserName; Roles = @($Role | ForEach-Object -Process { $_['RoleName'] }) }
    Get-SqlWizardCustomer -Context $Context -Id $customerId
}
