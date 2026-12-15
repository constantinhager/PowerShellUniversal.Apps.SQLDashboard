function Get-SqlWizardCustomerRole {
    <#
    .SYNOPSIS
        Returns the PSU roles recorded for the customers the caller may see.

    .DESCRIPTION
        Reads the CustomerRole rows of every customer the caller has a role
        for, or of all customers for an Administrator, optionally of one
        customer only. Rows of other customers are never returned.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Returns only the roles of this customer.

    .PARAMETER IncludeDeactivated
        Also returns the roles of deactivated customers, for an Administrator
        only; reactivating a customer recreates its PSU roles from them.

    .EXAMPLE
        Get-SqlWizardCustomerRole -Context $adminContext

        Returns the roles of every customer.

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
        $CustomerId,

        [Parameter()]
        [switch]
        $IncludeDeactivated
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection -IncludeDeactivated:$IncludeDeactivated
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed    = ConvertTo-Json -InputObject @($access.Keys) -Compress
            CustomerId = if ($PSBoundParameters.ContainsKey('CustomerId')) { $CustomerId } else { $null }
        }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT Id, CustomerId, RoleName, Permission, IdentityGroup
FROM CustomerRole
WHERE CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($CustomerId IS NULL OR CustomerId = $CustomerId)
ORDER BY RoleName;
'@

        foreach ($row in $rows) {
            [pscustomobject]@{
                PSTypeName    = 'SqlWizard.CustomerRole'
                Id            = $row.Id
                CustomerId    = $row.CustomerId
                RoleName      = $row.RoleName
                Permission    = $row.Permission
                IdentityGroup = $row.IdentityGroup
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
