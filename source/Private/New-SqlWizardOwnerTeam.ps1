function New-SqlWizardOwnerTeam {
    <#
    .SYNOPSIS
        Adds an owner team to a customer.

    .DESCRIPTION
        Adds a team that owns a part of the install the SQL team may not do
        itself, for example AD or Network (phase 2 plan P42). Its profiles
        can then set an execution mode for the steps of that team. The name
        is unique within the customer in any letter case; SQL is refused,
        because that team is always there. Needs the customer's Admin role or
        the PSU role Administrator; for a customer the caller cannot see the
        error is the same as for an unknown customer.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        ID of the customer that gets the team.

    .PARAMETER Name
        Name of the team as the steps name it in OwnerTeam, for example AD.

    .EXAMPLE
        New-SqlWizardOwnerTeam -Context $context -CustomerId $customer.Id -Name 'AD'

        Adds the owner team AD.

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
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $Name = $Name.Trim()
    $nameError = Test-SqlWizardValue -Kind TeamName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new("Team name: $nameError")
    }
    if ($Name -eq 'SQL') {
        throw [System.ArgumentException]::new('Team name: the team SQL is always there; it runs the package.')
    }
    if (-not $PSCmdlet.ShouldProcess($Name, 'Add owner team')) {
        return
    }

    $teamId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$CustomerId' was not found, or it is deactivated.")
        }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ CustomerId = $CustomerId; Name = $Name } -CommandText 'SELECT COUNT(*) FROM OwnerTeam WHERE CustomerId = $CustomerId AND Name = $Name;') -gt 0) {
            throw [System.InvalidOperationException]::new("A team named $Name exists already.")
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $teamId; CustomerId = $CustomerId; Name = $Name; CreatedAt = [datetime]::UtcNow.ToString('o'); CreatedBy = $Context.UserName } -CommandText 'INSERT INTO OwnerTeam (Id, CustomerId, Name, CreatedAt, CreatedBy) VALUES ($Id, $CustomerId, $Name, $CreatedAt, $CreatedBy);'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added the owner team $Name for customer $CustomerId." -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $teamId; CustomerId = $CustomerId; UserName = $Context.UserName }
    Get-SqlWizardOwnerTeam -Context $Context -Id $teamId
}
