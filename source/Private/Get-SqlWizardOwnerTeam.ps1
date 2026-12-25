function Get-SqlWizardOwnerTeam {
    <#
    .SYNOPSIS
        Returns the owner teams of the caller's customers.

    .DESCRIPTION
        Returns every owner team of every customer the caller has a role for
        (phase 2 plan P42), sorted by customer and name, each with the
        profiles that set an execution mode for it (ProfileModes, for example
        Environment Prod with Handoff), its identity group and PSU role when
        one is set (IdentityGroup, RoleName, plan P49), and the number of its
        open requests (OpenRequests: Created, Sent, Checking, or
        CheckFailed). The team SQL is not stored and not
        returned: it is always there and always runs as Execute. Nobody sees
        another customer's teams.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Returns only the teams of this customer.

    .PARAMETER Id
        Returns only the owner team with this ID, when the caller can see its customer.

    .EXAMPLE
        Get-SqlWizardOwnerTeam -Context $context -CustomerId $customer.Id

        Returns the customer's owner teams, for example AD and Network.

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
        $Id
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }
        $queryParameters = @{
            Allowed    = ConvertTo-Json -InputObject @($access.Keys) -Compress
            CustomerId    = if ($CustomerId) { $CustomerId } else { $null }
            Id            = if ($Id) { $Id } else { $null }
        }
        $teamRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT t.Id, t.CustomerId, c.Name AS CustomerName, t.Name, t.CreatedAt, t.CreatedBy, r.IdentityGroup, r.RoleName,
    (SELECT COUNT(*) FROM PrerequisiteRequest q WHERE q.OwnerTeamId = t.Id AND q.Status IN ('Created', 'Sent', 'Checking', 'CheckFailed')) AS OpenRequests
FROM OwnerTeam t
JOIN Customer c ON c.Id = t.CustomerId
LEFT JOIN CustomerRole r ON r.OwnerTeamId = t.Id
WHERE t.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($CustomerId IS NULL OR t.CustomerId = $CustomerId)
  AND ($Id IS NULL OR t.Id = $Id)
ORDER BY c.Name, t.Name;
'@)
        if ($teamRows.Count -eq 0) {
            return
        }
        $modeRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ CustomerIds = ConvertTo-Json -InputObject @($teamRows.CustomerId | Select-Object -Unique) -Compress } -CommandText @'
SELECT l.CustomerId, l.Name AS LayerName, p.Name AS ProfileName, m.key AS Team, m.value AS Mode
FROM Profile p
JOIN ProfileLayer l ON l.Id = p.LayerId
JOIN json_each(p.ExecutionModes) m
WHERE l.CustomerId IN (SELECT value FROM json_each($CustomerIds))
ORDER BY l.Position, p.Name;
'@)
    }
    finally {
        $connection.Dispose()
    }

    foreach ($teamRow in $teamRows) {
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.OwnerTeam'
            Id            = $teamRow.Id
            CustomerId    = $teamRow.CustomerId
            CustomerName  = $teamRow.CustomerName
            Name          = $teamRow.Name
            CreatedAt     = $teamRow.CreatedAt
            CreatedBy     = $teamRow.CreatedBy
            IdentityGroup = [string]$teamRow.IdentityGroup
            RoleName      = [string]$teamRow.RoleName
            OpenRequests  = [int]$teamRow.OpenRequests
            ProfileModes  = @(foreach ($modeRow in $modeRows | Where-Object -FilterScript { $_.CustomerId -eq $teamRow.CustomerId -and $_.Team -eq $teamRow.Name }) {
                    [pscustomobject]@{ Origin = "$($modeRow.LayerName) $($modeRow.ProfileName)"; Mode = $modeRow.Mode }
                })
        }
    }
}
