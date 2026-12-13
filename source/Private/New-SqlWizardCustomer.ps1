function New-SqlWizardCustomer {
    <#
    .SYNOPSIS
        Adds a customer, the tenancy boundary of the wizard data.

    .DESCRIPTION
        Inserts a customer with a new GUID and returns it. Only a caller with
        the PSU role Administrator may add customers. Customer names are unique,
        without regard to case, because they prefix the customer's PSU role
        names.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Name
        Unique customer name of 1 to 32 letters, digits, or hyphens, for
        example Contoso. It becomes the prefix of the customer's PSU roles,
        such as Contoso-Author.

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
        $Name
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can add customers.')
    }

    if (-not $PSCmdlet.ShouldProcess($Name, 'Add customer')) {
        return
    }

    $customerId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO Customer (Id, Name, CreatedAt, CreatedBy) VALUES ($Id, $Name, $CreatedAt, $CreatedBy);' -Parameter @{
            Id        = $customerId
            Name      = $Name
            CreatedAt = [datetime]::UtcNow.ToString('o')
            CreatedBy = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added customer $Name." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $customerId; UserName = $Context.UserName }
    Get-SqlWizardCustomer -Context $Context -Id $customerId
}
