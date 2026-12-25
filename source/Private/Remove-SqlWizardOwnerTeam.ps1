function Remove-SqlWizardOwnerTeam {
    <#
    .SYNOPSIS
        Removes an owner team that no profile sets a mode for.

    .DESCRIPTION
        Removes an owner team of a customer (phase 2 plan P42), for example
        one added by mistake. A team that a profile still sets an execution
        mode for is refused with the names of those profiles, so a profile
        never keeps a mode for a team that is gone. Steps of a removed team
        run as Execute again. Needs the customer's Admin role or the PSU role
        Administrator.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the team to remove.

    .EXAMPLE
        Remove-SqlWizardOwnerTeam -Context $context -Id $team.Id

        Removes the team.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Void])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    if (-not $PSCmdlet.ShouldProcess($Id, 'Remove owner team')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT Id, CustomerId, Name FROM OwnerTeam WHERE Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Owner team '$Id' was not found, or its customer is deactivated.")
        }
        $users = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ CustomerId = $row.CustomerId; Path = "`$.`"$($row.Name)`"" } -CommandText @'
SELECT l.Name || ' ' || p.Name AS Origin
FROM Profile p
JOIN ProfileLayer l ON l.Id = p.LayerId
WHERE l.CustomerId = $CustomerId AND json_extract(p.ExecutionModes, $Path) IS NOT NULL
ORDER BY l.Position, p.Name;
'@)
        if ($users.Count -gt 0) {
            throw [System.InvalidOperationException]::new("The team $($row.Name) has an execution mode in the profiles $(@($users.Origin) -join ', '). Set it to Not set there first.")
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id } -CommandText 'DELETE FROM OwnerTeam WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) removed the owner team $($row.Name)." -Tag 'OwnerTeam', 'Audit' -Data @{ OwnerTeamId = $Id; CustomerId = $row.CustomerId; UserName = $Context.UserName }
}
