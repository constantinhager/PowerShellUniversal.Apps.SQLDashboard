function Get-SqlWizardRequestScope {
    <#
    .SYNOPSIS
        Returns, per customer, which prerequisite requests the caller sees and may mark done.

    .DESCRIPTION
        Phase 2 plan P22 and P50. A role of the customer (Reader, Author,
        Admin, or StepMaintainer) and the PSU role Administrator show every
        team's requests of the customer; the role of an owner team shows
        that team's requests only. The customer's Admin and Administrator
        may mark every request done, a team member those of the team. Each
        value has AllTeams, TeamIds (the caller's teams), and Admin.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection.

    .EXAMPLE
        Get-SqlWizardRequestScope -Context $context -Connection $connection

        Returns @{ <Lab id> = @{ AllTeams = $false; TeamIds = @(<AD id>); Admin = $false } } for a member of Lab-OwnerTeam-AD.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Connection
    )

    $scope = @{}
    $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $Connection
    $administered = Get-SqlWizardCustomerAccess -Context $Context -Connection $Connection -Administered
    foreach ($customerId in $access.Keys) {
        $scope[$customerId] = @{ AllTeams = $true; TeamIds = [string[]]@(); Admin = $administered.ContainsKey($customerId) }
    }
    $teams = Get-SqlWizardCustomerAccess -Context $Context -Connection $Connection -OwnerTeam
    foreach ($customerId in $teams.Keys) {
        if (-not $scope.ContainsKey($customerId)) {
            $scope[$customerId] = @{ AllTeams = $false; TeamIds = [string[]]@(); Admin = $false }
        }
        $scope[$customerId].TeamIds = [string[]]@($teams[$customerId])
    }
    $scope
}
