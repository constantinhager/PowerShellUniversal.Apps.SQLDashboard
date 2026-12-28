function Get-SqlWizardCustomer {
    <#
    .SYNOPSIS
        Returns the customers the caller may access, with the caller's permission.

    .DESCRIPTION
        Returns every customer the caller can read, or one customer by ID. Each
        result carries the caller's permission on it, Read or Author,
        whether the caller may administer it (CanAdminister: the PSU role
        Administrator or the customer's Admin role, plan P30), and its
        status, Active or Deactivated. A customer the caller cannot access is
        never returned, also not by ID; a deactivated one only to an
        Administrator with -IncludeDeactivated.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of one customer. Without it, all accessible customers are returned.

    .PARAMETER IncludeDeactivated
        Also returns deactivated customers, for an Administrator only.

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
        $Id,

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
        $administered = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection -IncludeDeactivated:$IncludeDeactivated -Administered
        $stepMaintained = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection -IncludeDeactivated:$IncludeDeactivated -StepMaintained

        $queryParameters = @{
            Allowed = ConvertTo-Json -InputObject @($access.Keys) -Compress
            Id      = if ($PSBoundParameters.ContainsKey('Id')) { $Id } else { $null }
        }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters         -CommandText 'SELECT Id, Name, CreatedAt, CreatedBy, DeactivatedAt, DeactivatedBy, SsmsLayoutPath, SoftwareManagedBy, SsmsVersion, SsmsVersionChangedAt, SsmsVersionChangedBy FROM Customer WHERE Id IN (SELECT value FROM json_each($Allowed)) AND ($Id IS NULL OR Id = $Id) ORDER BY Name;'

        foreach ($row in $rows) {
            [pscustomobject]@{
                        PSTypeName    = 'SqlWizard.Customer'
                        Id            = $row.Id
                        Name          = $row.Name
                        Permission    = $access[$row.Id]
                        CanAdminister = $administered.ContainsKey($row.Id)
                        CanMaintainSteps = $stepMaintained.ContainsKey($row.Id)
                        Status        = if ($row.DeactivatedAt) { 'Deactivated' } else { 'Active' }
                        CreatedAt     = $row.CreatedAt
                        CreatedBy     = $row.CreatedBy
                        DeactivatedAt = $row.DeactivatedAt
                        DeactivatedBy = $row.DeactivatedBy
                        SsmsLayoutPath = $row.SsmsLayoutPath
                        SoftwareManagedBy = [string]$row.SoftwareManagedBy
                        SsmsVersion   = $row.SsmsVersion
                        SsmsVersionChangedAt = $row.SsmsVersionChangedAt
                        SsmsVersionChangedBy = $row.SsmsVersionChangedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
