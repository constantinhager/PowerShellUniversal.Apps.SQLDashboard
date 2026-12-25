function Remove-SqlWizardProfile {
    <#
    .SYNOPSIS
        Removes a profile that no install definition uses.

    .DESCRIPTION
        Removes a profile of a customer's layer, for example an environment
        that is no longer needed (phase 2 plan P33). While install
        definitions use the profile the removal is refused, and the message
        names them, so no definition changes without the user noticing; the
        user switches them to another profile first. Needs the customer's
        Admin role or the PSU role Administrator (plan P30); a profile of a
        customer the caller cannot administer is reported like an unknown one.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the profile to remove.

    .EXAMPLE
        Remove-SqlWizardProfile -Context $context -Id $profile.Id

        Removes the profile, or explains which definitions still use it.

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

    if (-not $PSCmdlet.ShouldProcess($Id, 'Remove profile')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT p.Id, p.Name, l.Name AS LayerName, l.CustomerId FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$Id' was not found, or its customer is deactivated.")
        }
        $users = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT d.Name FROM DefinitionProfile dp JOIN InstallDefinition d ON d.Id = dp.DefinitionId WHERE dp.ProfileId = $Id ORDER BY d.Name;')
        if ($users.Count -gt 0) {
            throw [System.InvalidOperationException]::new("The profile $($row.Name) is used by $(@($users.Name) -join ', '). Choose another profile of the layer $($row.LayerName) for them first.")
        }
        # A key's secret lives in PSU's vault; revoking it removes the secret (phase 2 plan P24).
        $keys = [int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $Id } -CommandText 'SELECT COUNT(*) FROM SigningKey WHERE ProfileId = $Id AND RevokedAt IS NULL;')
        if ($keys -gt 0) {
            throw [System.InvalidOperationException]::new("The profile $($row.Name) has $keys signing key(s) that are not revoked. Revoke them on its card Verification first.")
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id } -CommandText 'DELETE FROM SigningKey WHERE ProfileId = $Id;'
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id } -CommandText 'DELETE FROM Profile WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) removed the profile $($row.Name) of the layer $($row.LayerName)." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $Id; CustomerId = $row.CustomerId; UserName = $Context.UserName }
}
