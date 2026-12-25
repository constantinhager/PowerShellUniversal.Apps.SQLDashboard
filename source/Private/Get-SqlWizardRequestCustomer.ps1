function Get-SqlWizardRequestCustomer {
    <#
    .SYNOPSIS
        Returns the customers whose prerequisite requests the caller sees, with the open count.

    .DESCRIPTION
        Phase 2 WP15, for the menu entry and the customer choice of
        Customer > Requests. One entry per active customer in the caller's
        request scope (Get-SqlWizardRequestScope): AllTeams for a role of
        the customer or Administrator, the names of the caller's owner
        teams, Admin, and OpenRequests, the number of open requests the
        caller sees. A user with only an owner team role sees that
        customer here, although Get-SqlWizardCustomer does not list it.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .EXAMPLE
        Get-SqlWizardRequestCustomer -Context $context

        Returns Lab with TeamNames AD and OpenRequests 2 for a member of Lab-OwnerTeam-AD.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $scope = Get-SqlWizardRequestScope -Context $Context -Connection $connection
        if ($scope.Count -eq 0) {
            return
        }
        $teamNames = @{}
        foreach ($team in @(Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Id, Name FROM OwnerTeam;')) {
            $teamNames[[string]$team.Id] = [string]$team.Name
        }
        $openRows = @(Invoke-SqlWizardQuery -Connection $connection -CommandText @'
SELECT d.CustomerId, r.OwnerTeamId, COUNT(*) AS Requests
FROM PrerequisiteRequest r
JOIN InstallDefinition d ON d.Id = r.DefinitionId
WHERE r.Status IN ('Created', 'Sent', 'Checking', 'CheckFailed')
GROUP BY d.CustomerId, r.OwnerTeamId;
'@)
        foreach ($customer in @(Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Id, Name FROM Customer WHERE DeactivatedAt IS NULL ORDER BY Name;')) {
            $customerScope = $scope[[string]$customer.Id]
            if (-not $customerScope) {
                continue
            }
            $open = 0
            foreach ($openRow in @($openRows | Where-Object -FilterScript { $_.CustomerId -eq $customer.Id })) {
                if ($customerScope.AllTeams -or ($openRow.OwnerTeamId -and [string]$openRow.OwnerTeamId -in $customerScope.TeamIds)) {
                    $open += [int]$openRow.Requests
                }
            }
            [pscustomobject]@{
                PSTypeName   = 'SqlWizard.RequestCustomer'
                Id           = [string]$customer.Id
                Name         = [string]$customer.Name
                AllTeams     = [bool]$customerScope.AllTeams
                Admin        = [bool]$customerScope.Admin
                TeamIds      = [string[]]@($customerScope.TeamIds)
                TeamNames    = [string[]]@($customerScope.TeamIds | ForEach-Object -Process { $teamNames[$_] } | Where-Object -FilterScript { $_ } | Sort-Object)
                OpenRequests = $open
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
