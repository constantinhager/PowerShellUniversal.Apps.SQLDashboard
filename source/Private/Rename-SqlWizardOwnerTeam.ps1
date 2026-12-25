function Rename-SqlWizardOwnerTeam {
    <#
    .SYNOPSIS
        Renames an owner team of a customer.

    .DESCRIPTION
        Gives an owner team a new name (phase 2 plan P42) and moves the
        execution modes the customer's profiles set for it to the new name in
        the same transaction, together with the name of its role record
        (<Customer>-OwnerTeam-<Team>, plan P49) and the team name its requests
        show. Saved definition versions keep the name they were saved with. The name rules of New-SqlWizardOwnerTeam apply.
        Needs the customer's Admin role or the PSU role Administrator.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the team to rename.

    .PARAMETER Name
        New name of the team, as the steps name it in OwnerTeam.

    .EXAMPLE
        Rename-SqlWizardOwnerTeam -Context $context -Id $team.Id -Name 'Directory'

        Renames the team and the modes the profiles set for it.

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
        $Id,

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
    if (-not $PSCmdlet.ShouldProcess($Id, "Rename owner team to $Name")) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT t.Id, t.CustomerId, t.Name, c.Name AS CustomerName FROM OwnerTeam t JOIN Customer c ON c.Id = t.CustomerId WHERE t.Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Owner team '$Id' was not found, or its customer is deactivated.")
        }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ CustomerId = $row.CustomerId; Name = $Name; Id = $Id } -CommandText 'SELECT COUNT(*) FROM OwnerTeam WHERE CustomerId = $CustomerId AND Name = $Name AND Id <> $Id;') -gt 0) {
            throw [System.InvalidOperationException]::new("A team named $Name exists already.")
        }
        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id; Name = $Name } -CommandText 'UPDATE OwnerTeam SET Name = $Name WHERE Id = $Id;'
            # The team's role follows the name (plan P49); Rename-SqlWizardAppOwnerTeam replaces the PSU role.
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id; RoleName = "$($row.CustomerName)-OwnerTeam-$Name" } -CommandText 'UPDATE CustomerRole SET RoleName = $RoleName WHERE OwnerTeamId = $Id;'
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id; Name = $Name } -CommandText 'UPDATE PrerequisiteRequest SET TeamName = $Name WHERE OwnerTeamId = $Id;'
            # Team names hold letters and digits only, so the JSON paths need no escaping.
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ CustomerId = $row.CustomerId; OldPath = "`$.`"$($row.Name)`""; NewPath = "`$.`"$Name`"" } -CommandText @'
UPDATE Profile
SET ExecutionModes = json_set(json_remove(ExecutionModes, $OldPath), $NewPath, json_extract(ExecutionModes, $OldPath))
WHERE json_extract(ExecutionModes, $OldPath) IS NOT NULL
  AND LayerId IN (SELECT Id FROM ProfileLayer WHERE CustomerId = $CustomerId);
'@
            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) renamed the owner team $($row.Name) to $Name." -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $Id; CustomerId = $row.CustomerId; UserName = $Context.UserName }
    Get-SqlWizardOwnerTeam -Context $Context -Id $Id
}
