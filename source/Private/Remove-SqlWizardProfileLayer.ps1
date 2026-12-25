function Remove-SqlWizardProfileLayer {
    <#
    .SYNOPSIS
        Removes an empty profile layer of a customer.

    .DESCRIPTION
        Removes a layer that holds no profiles, for example one added by
        mistake, and closes the gap in the customer's merge order (phase 2
        plan P33). A layer with profiles is refused: its profiles may be
        chosen by definitions. Needs the customer's Admin role or the PSU role
        Administrator (plan P30).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the layer to remove.

    .EXAMPLE
        Remove-SqlWizardProfileLayer -Context $context -Id $layer.Id

        Removes the empty layer.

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

    if (-not $PSCmdlet.ShouldProcess($Id, 'Remove profile layer')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT Id, CustomerId, Name FROM ProfileLayer WHERE Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile layer '$Id' was not found, or its customer is deactivated.")
        }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $Id } -CommandText 'SELECT COUNT(*) FROM Profile WHERE LayerId = $Id;') -gt 0) {
            throw [System.InvalidOperationException]::new("The layer $($row.Name) still has profiles. Only an empty layer can be removed.")
        }
        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $Id } -CommandText 'DELETE FROM ProfileLayer WHERE Id = $Id;'
            $remaining = @((Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -Parameter @{ CustomerId = $row.CustomerId } -CommandText 'SELECT Id FROM ProfileLayer WHERE CustomerId = $CustomerId ORDER BY Position;').Id)
            for ($position = 0; $position -lt $remaining.Count; $position++) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ Id = $remaining[$position]; Position = $position + 1 } -CommandText 'UPDATE ProfileLayer SET Position = $Position WHERE Id = $Id;'
            }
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

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) removed the profile layer $($row.Name)." -Tag 'Profile', 'Audit' -Data @{ LayerId = $Id; CustomerId = $row.CustomerId; UserName = $Context.UserName }
}
