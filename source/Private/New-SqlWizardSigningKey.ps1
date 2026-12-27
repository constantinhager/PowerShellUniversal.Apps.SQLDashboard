function New-SqlWizardSigningKey {
    <#
    .SYNOPSIS
        Creates a signing key for the profile that sets the verification channel.

    .DESCRIPTION
        Phase 2 plan P24 and P51. Creates 32 random bytes as the key, with an
        ID such as k-7C2E91 that travels in each signed result, valid for 90
        days. Only a profile that sets a channel (Manual or Direct, whose
        custom steps still need the run host's result) owns keys, and only
        the customer's Admin or an Administrator creates one. -StoreSecret
        receives the secret name and the key inside the database transaction
        and puts the key into PSU's vault; when it fails, nothing is stored.
        With -Rotate the older active keys of the profile stay accepted for 7
        more days at most, never after their expiry. The key itself is
        returned once and never kept in the database.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER ProfileId
        ID of the profile that sets the manual channel and gets the key.

    .PARAMETER Rotate
        Lets the older active keys of the profile retire within 7 days.

    .PARAMETER StoreSecret
        Script block that stores the key in PSU's vault, called with the
        secret name and the key as arguments before the commit.

    .EXAMPLE
        New-SqlWizardSigningKey -Context $context -ProfileId $prod.Id -StoreSecret { param ($Name, $Value) Set-SqlWizardSigningSecret -Name $Name -Value $Value -Confirm:$false } -Confirm:$false

        Creates a key for Environment Prod and returns it with its ID.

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
        $ProfileId,

        [Parameter()]
        [switch]
        $Rotate,

        [Parameter(Mandatory)]
        [scriptblock]
        $StoreSecret
    )

    $now = [datetime]::UtcNow
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $ProfileId } -CommandText 'SELECT p.Id, p.Name, p.VerificationChannel, l.Name AS LayerName, l.CustomerId FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$ProfileId' was not found, or you do not administer its customer.")
        }
        if ($row.VerificationChannel -cnotin 'Manual', 'Direct') {
            throw [System.InvalidOperationException]::new("The profile $($row.LayerName) $($row.Name) sets no verification channel. Set one and save the profile first; only the profile that sets the channel owns keys.")
        }
        if (-not $PSCmdlet.ShouldProcess("$($row.LayerName) $($row.Name)", $(if ($Rotate) { 'Rotate the signing key' } else { 'Create a signing key' }))) {
            return
        }

        $bytes = [byte[]]::new(32)
        [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
        $secret = [Convert]::ToBase64String($bytes)
        $idBytes = [byte[]]::new(3)
        [System.Security.Cryptography.RandomNumberGenerator]::Fill($idBytes)
        $keyId = 'k-' + [Convert]::ToHexString($idBytes)
        $secretName = 'SqlWizardSigningKey_' + $keyId.Substring(2)
        $expiresAt = $now.AddDays(90)

        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ KeyId = $keyId; ProfileId = $ProfileId; SecretName = $secretName; Now = $now.ToString('o'); By = $Context.UserName; Expires = $expiresAt.ToString('o') } -CommandText 'INSERT INTO SigningKey (KeyId, ProfileId, SecretName, CreatedAt, CreatedBy, ExpiresAt, AcceptedUntil) VALUES ($KeyId, $ProfileId, $SecretName, $Now, $By, $Expires, $Expires);'
            if ($Rotate) {
                # The older keys stay accepted for 7 days at most, never after their expiry (plan P24).
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{ ProfileId = $ProfileId; KeyId = $keyId; Now = $now.ToString('o'); Retire = $now.AddDays(7).ToString('o') } -CommandText 'UPDATE SigningKey SET AcceptedUntil = MIN(AcceptedUntil, $Retire) WHERE ProfileId = $ProfileId AND KeyId <> $KeyId AND RevokedAt IS NULL AND AcceptedUntil > $Now;'
            }
            & $StoreSecret $secretName $secret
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

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) $(if ($Rotate) { 'rotated' } else { 'created' }) signing key $keyId of profile $($row.LayerName) $($row.Name)." -Tag 'SigningKey', 'Audit' -Data @{ KeyId = $keyId; ProfileId = $ProfileId; CustomerId = $row.CustomerId; Rotate = $Rotate.IsPresent; UserName = $Context.UserName }
    [pscustomobject]@{
        PSTypeName  = 'SqlWizard.NewSigningKey'
        KeyId       = $keyId
        ProfileId   = $ProfileId
        ProfileName = "$($row.LayerName) $($row.Name)"
        SecretName  = $secretName
        Secret      = $secret
        ExpiresAt   = $expiresAt
    }
}
