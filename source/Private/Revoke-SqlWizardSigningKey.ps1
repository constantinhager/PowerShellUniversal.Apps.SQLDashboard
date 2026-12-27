function Revoke-SqlWizardSigningKey {
    <#
    .SYNOPSIS
        Revokes a signing key, so PSU refuses every result it signs from now on.

    .DESCRIPTION
        Phase 2 plan P24. Sets the revocation time and who revoked the key,
        and ends its acceptance at once; an expired key may be revoked too,
        which lets the caller remove its secret from PSU's vault. Needs the
        customer's Admin role or the PSU role Administrator. Returns the
        key's metadata with the secret name, so the caller removes the
        secret from the vault.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER KeyId
        ID of the key to revoke, such as k-7C2E91.

    .EXAMPLE
        Revoke-SqlWizardSigningKey -Context $context -KeyId 'k-7C2E91' -Confirm:$false

        Revokes the key and returns it with the status Revoked.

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
        $KeyId
    )

    $key = Get-SqlWizardSigningKey -Context $Context -KeyId $KeyId
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not $key -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $key.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Signing key '$KeyId' was not found, or you do not administer its customer.")
        }
        if ($key.Status -eq 'Revoked') {
            throw [System.InvalidOperationException]::new("The signing key $KeyId is revoked already.")
        }
        if (-not $PSCmdlet.ShouldProcess($KeyId, 'Revoke the signing key')) {
            return
        }
        $now = [datetime]::UtcNow.ToString('o')
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ KeyId = $KeyId; Now = $now; By = $Context.UserName } -CommandText 'UPDATE SigningKey SET RevokedAt = $Now, RevokedBy = $By, AcceptedUntil = MIN(AcceptedUntil, $Now) WHERE KeyId = $KeyId AND RevokedAt IS NULL;'
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) revoked signing key $KeyId of profile $($key.LayerName) $($key.ProfileName)." -Tag 'SigningKey', 'Audit' -Data @{ KeyId = $KeyId; ProfileId = $key.ProfileId; CustomerId = $key.CustomerId; UserName = $Context.UserName }
    Get-SqlWizardSigningKey -Context $Context -KeyId $KeyId
}
