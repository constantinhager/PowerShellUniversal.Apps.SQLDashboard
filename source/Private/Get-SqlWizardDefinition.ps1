function Get-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Returns the install definitions the caller may read.

    .DESCRIPTION
        Returns install definitions of every customer the caller can read,
        optionally only one customer's, or one definition by ID. Each result
        names its latest saved version (0 when none is saved yet) with its
        topology, the profiles it chose in layer order with ProfileSummary,
        their names in one line (phase 2 plan P33), its status (Draft
        without a saved version, Generated when the latest version has a
        package, Saved otherwise), and the version and time of its last
        package. A definition of a customer the caller cannot access is never
        returned, also not by ID.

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
WITH Latest AS (
    SELECT v.DefinitionId, v.Id AS VersionId, v.Version, v.Topology
    FROM DefinitionVersion v
    WHERE v.Version = (SELECT MAX(v2.Version) FROM DefinitionVersion v2 WHERE v2.DefinitionId = v.DefinitionId)
),
LastPackage AS (
    SELECT pv.DefinitionId, pv.Version, p.CreatedAt,
           ROW_NUMBER() OVER (PARTITION BY pv.DefinitionId ORDER BY p.CreatedAt DESC) AS RowNumber
    FROM Package p
    JOIN DefinitionVersion pv ON pv.Id = p.DefinitionVersionId
)
SELECT d.Id, d.CustomerId, c.Name AS CustomerName, d.Name, d.Owner, d.CreatedAt, d.CreatedBy,
       COALESCE(l.Version, 0) AS LatestVersion, l.Topology,
       (SELECT COUNT(*) FROM Package p WHERE p.DefinitionVersionId = l.VersionId) AS LatestPackageCount,
       lp.Version AS LastPackageVersion, lp.CreatedAt AS LastPackageAt
FROM InstallDefinition d
JOIN Customer c ON c.Id = d.CustomerId
LEFT JOIN Latest l ON l.DefinitionId = d.Id
LEFT JOIN LastPackage lp ON lp.DefinitionId = d.Id AND lp.RowNumber = 1
WHERE d.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($Id IS NULL OR d.Id = $Id)
  AND ($CustomerId IS NULL OR d.CustomerId = $CustomerId)
ORDER BY c.Name, d.Name;
'@

        $profileRows = @(if (@($rows).Count -gt 0) {
                Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Ids = ConvertTo-Json -InputObject @(@($rows).Id) -Compress } -CommandText 'SELECT dp.DefinitionId, dp.LayerId, l.Name AS LayerName, dp.ProfileId, p.Name AS ProfileName FROM DefinitionProfile dp JOIN ProfileLayer l ON l.Id = dp.LayerId JOIN Profile p ON p.Id = dp.ProfileId WHERE dp.DefinitionId IN (SELECT value FROM json_each($Ids)) ORDER BY l.Position;'
            })

        foreach ($row in $rows) {
            $latestVersion = [int]$row.LatestVersion
            $chosenProfiles = @(foreach ($profileRow in $profileRows | Where-Object -Property DefinitionId -EQ $row.Id) {
                    [pscustomobject]@{
                        LayerId     = $profileRow.LayerId
                        LayerName   = $profileRow.LayerName
                        ProfileId   = $profileRow.ProfileId
                        ProfileName = $profileRow.ProfileName
                    }
                })
            [pscustomobject]@{
                PSTypeName         = 'SqlWizard.InstallDefinition'
                Id                 = $row.Id
                CustomerId         = $row.CustomerId
                CustomerName       = $row.CustomerName
                Name               = $row.Name
                Owner              = $row.Owner
                LatestVersion      = $latestVersion
                Topology           = $row.Topology
                Profiles           = $chosenProfiles
                ProfileSummary     = (@($chosenProfiles.ProfileName) -join ', ')
                Status             = if ($latestVersion -eq 0) { 'Draft' } elseif ([int]$row.LatestPackageCount -gt 0) { 'Generated' } else { 'Saved' }
                LastPackageVersion = if ($null -ne $row.LastPackageVersion) { [int]$row.LastPackageVersion }
                LastPackageAt      = $row.LastPackageAt
                Permission         = $access[$row.CustomerId]
                CreatedAt          = $row.CreatedAt
                CreatedBy          = $row.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
