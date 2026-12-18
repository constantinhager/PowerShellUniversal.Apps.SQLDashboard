function Get-SqlWizardProfile {
    <#
    .SYNOPSIS
        Returns the environment profiles of the caller's customers with their site profiles.

    .DESCRIPTION
        Returns one object per environment profile of every customer the
        caller may access, ordered by customer and name, each with its site
        profiles in Sites. Settings come back as hashtables. Each profile
        also counts the install definitions that use it, so the profiles
        page can tell which profiles are in use. Any permission on a
        customer is enough to read, because the wizard offers the sites of
        a customer to its Authors; only an Administrator changes profiles
        (phase 2 plan P16). Customer access comes from
        Get-SqlWizardCustomerAccess, so the customer check lives in one place.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER CustomerId
        Returns only the profiles of this customer.

    .PARAMETER EnvironmentProfileId
        Returns only this environment profile.

    .EXAMPLE
        Get-SqlWizardProfile -Context $context -CustomerId $customer.Id

        Returns the customer's environment profiles, for example Dev and
        Prod, each with its sites.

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
        [string]
        $EnvironmentProfileId
    )

    $readSettings = {
        param ($Json)
        $settings = if ($Json) { ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32 } else { $null }
        if ($null -eq $settings) { @{} } else { $settings }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed       = ConvertTo-Json -InputObject @($access.Keys) -Compress
            CustomerId    = if ($PSBoundParameters.ContainsKey('CustomerId')) { $CustomerId } else { $null }
            EnvironmentId = if ($PSBoundParameters.ContainsKey('EnvironmentProfileId')) { $EnvironmentProfileId } else { $null }
        }
        $environmentRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT e.Id, e.CustomerId, c.Name AS CustomerName, e.Name, e.Settings, e.MediaMode, e.UpdatedAt, e.UpdatedBy
FROM EnvironmentProfile e
JOIN Customer c ON c.Id = e.CustomerId
WHERE e.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($CustomerId IS NULL OR e.CustomerId = $CustomerId)
  AND ($EnvironmentId IS NULL OR e.Id = $EnvironmentId)
ORDER BY c.Name, e.Name;
'@)
        if ($environmentRows.Count -eq 0) {
            return
        }

        $siteParameters = @{ EnvironmentIds = ConvertTo-Json -InputObject @($environmentRows.Id) -Compress }
        $siteRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter $siteParameters -CommandText @'
SELECT s.Id, s.EnvironmentProfileId, s.Name, s.Settings, s.UpdatedAt, s.UpdatedBy,
       (SELECT COUNT(*) FROM InstallDefinition d WHERE d.SiteProfileId = s.Id) AS DefinitionCount
FROM SiteProfile s
WHERE s.EnvironmentProfileId IN (SELECT value FROM json_each($EnvironmentIds))
ORDER BY s.Name;
'@)
    }
    finally {
        $connection.Dispose()
    }

    foreach ($environmentRow in $environmentRows) {
        $sites = @(foreach ($siteRow in $siteRows | Where-Object -FilterScript { $_.EnvironmentProfileId -eq $environmentRow.Id }) {
                [pscustomobject]@{
                    PSTypeName           = 'SqlWizard.SiteProfile'
                    Id                   = $siteRow.Id
                    EnvironmentProfileId = $siteRow.EnvironmentProfileId
                    Name                 = $siteRow.Name
                    Settings             = & $readSettings $siteRow.Settings
                    DefinitionCount      = [int]$siteRow.DefinitionCount
                    UpdatedAt            = $siteRow.UpdatedAt
                    UpdatedBy            = $siteRow.UpdatedBy
                }
            })
        [pscustomobject]@{
            PSTypeName      = 'SqlWizard.EnvironmentProfile'
            Id              = $environmentRow.Id
            CustomerId      = $environmentRow.CustomerId
            CustomerName    = $environmentRow.CustomerName
            Name            = $environmentRow.Name
            Settings        = & $readSettings $environmentRow.Settings
            MediaMode       = $environmentRow.MediaMode
            DefinitionCount = [int](($sites | Measure-Object -Property DefinitionCount -Sum).Sum)
            UpdatedAt       = $environmentRow.UpdatedAt
            UpdatedBy       = $environmentRow.UpdatedBy
            Sites           = $sites
        }
    }
}
