function Get-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Returns the install definitions the caller may read.

    .DESCRIPTION
        Returns install definitions of every customer the caller can read,
        optionally only one customer's, or one definition by ID. Each result
        names its latest saved version, or 0 when none is saved yet. A
        definition of a customer the caller cannot access is never returned,
        also not by ID.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of one install definition.

    .PARAMETER CustomerId
        ID of a customer; returns only that customer's definitions.

    .EXAMPLE
        Get-SqlWizardDefinition -Context $context -CustomerId $customer.Id

        Lists the install definitions of one customer.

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
        [string]
        $CustomerId
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed    = ConvertTo-Json -InputObject @($access.Keys) -Compress
            Id         = if ($PSBoundParameters.ContainsKey('Id')) { $Id } else { $null }
            CustomerId = if ($PSBoundParameters.ContainsKey('CustomerId')) { $CustomerId } else { $null }
        }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT d.Id, d.CustomerId, c.Name AS CustomerName, d.SiteProfileId, d.Name, d.Owner, d.CreatedAt, d.CreatedBy,
       (SELECT COALESCE(MAX(v.Version), 0) FROM DefinitionVersion v WHERE v.DefinitionId = d.Id) AS LatestVersion
FROM InstallDefinition d
JOIN Customer c ON c.Id = d.CustomerId
WHERE d.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($Id IS NULL OR d.Id = $Id)
  AND ($CustomerId IS NULL OR d.CustomerId = $CustomerId)
ORDER BY c.Name, d.Name;
'@

        foreach ($row in $rows) {
            [pscustomobject]@{
                PSTypeName    = 'SqlWizard.InstallDefinition'
                Id            = $row.Id
                CustomerId    = $row.CustomerId
                CustomerName  = $row.CustomerName
                SiteProfileId = $row.SiteProfileId
                Name          = $row.Name
                Owner         = $row.Owner
                LatestVersion = [int]$row.LatestVersion
                Permission    = $access[$row.CustomerId]
                CreatedAt     = $row.CreatedAt
                CreatedBy     = $row.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
