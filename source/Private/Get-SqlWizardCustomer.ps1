function Get-SqlWizardCustomer {
    <#
    .SYNOPSIS
        Returns the customers the caller may access, with the caller's permission.

    .DESCRIPTION
        Returns every customer the caller can read, or one customer by ID. Each
        result carries the caller's permission on it, Read or Author. A customer
        the caller cannot access is never returned, also not by ID.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of one customer. Without it, all accessible customers are returned.

    .EXAMPLE
        Get-SqlWizardCustomer -Context $context

        Lists the customers the signed-in user may work with.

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

        [Parameter()]
        [string]
        $Id
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed = ConvertTo-Json -InputObject @($access.Keys) -Compress
            Id      = if ($PSBoundParameters.ContainsKey('Id')) { $Id } else { $null }
        }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText 'SELECT Id, Name, CreatedAt, CreatedBy FROM Customer WHERE Id IN (SELECT value FROM json_each($Allowed)) AND ($Id IS NULL OR Id = $Id) ORDER BY Name;'

        foreach ($row in $rows) {
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.Customer'
                Id         = $row.Id
                Name       = $row.Name
                Permission = $access[$row.Id]
                CreatedAt  = $row.CreatedAt
                CreatedBy  = $row.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
