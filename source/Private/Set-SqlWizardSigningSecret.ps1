function Set-SqlWizardSigningSecret {
    <#
    .SYNOPSIS
        Stores a signing key in PSU's secret vault and checks that it reads back.

    .DESCRIPTION
        Phase 2 plan P24: PSU keeps the signing keys of the manual channel
        in its secret vault, never in the wizard database. Creates the
        secret variable with New-PSUVariable in the vault named by the
        setting SqlInstallWizard.SigningKey.Vault, reads it back, and
        removes it again with an error when the vault returns another value,
        so a vault the app cannot read shows when the key is created. The
        error then names, for each vault PSU offers, which way of reading
        returned a stored probe value, so an administrator can set the
        vault that works; it never contains a key.

    .PARAMETER Name
        Name of the secret variable, such as SqlWizardSigningKey_7C2E91.

    .PARAMETER Value
        The signing key, Base64 encoded, to store in the vault.

    .EXAMPLE
        Set-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' -Value $key.Secret -Confirm:$false

        Stores the key in PSU's vault.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [ValidatePattern('^SqlWizardSigningKey_[0-9A-F]{6}$')]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Value
    )

    $vault = Get-PSFConfigValue -FullName 'SqlInstallWizard.SigningKey.Vault'
    if (-not $PSCmdlet.ShouldProcess("$Name in vault $vault", 'Store the signing key')) {
        return
    }
    $null = New-PSUVariable -Name $Name -Value $Value -Vault $vault -Description 'Signing key of the SQL Install Wizard manual verification channel (phase 2 WP16).' -ErrorAction Stop
    $stored = try { Get-SqlWizardSigningSecret -Name $Name -Vault $vault } catch { $null }
    if ($stored -cne $Value) {
        $findings = [System.Collections.Generic.List[string]]::new()
        $findings.Add("$($vault): $((Get-SqlWizardSigningSecret -Name $Name -Vault $vault -Expected $Value -Diagnose) -join '; ')")
        Remove-SqlWizardSigningSecret -Name $Name -Confirm:$false
        # Probe the other vaults with a throwaway value, so the message says which one works.
        $otherVaults = @(try { Get-PSUSecretVault -ErrorAction Stop | ForEach-Object -Process { [string]$_.Name } } catch { Write-PSFMessage -Level Verbose -Message "PSU listed no vaults: $($_.Exception.Message)" -Tag 'SigningKey' })
        foreach ($otherVault in @($otherVaults | Where-Object -FilterScript { $_ -and $_ -ne $vault })) {
            $probeName = 'SqlWizardSigningKey_000000'
            $probeValue = [guid]::NewGuid().ToString('N')
            try {
                $null = New-PSUVariable -Name $probeName -Value $probeValue -Vault $otherVault -ErrorAction Stop
                $findings.Add("$($otherVault): $((Get-SqlWizardSigningSecret -Name $probeName -Vault $otherVault -Expected $probeValue -Diagnose) -join '; ')")
            }
            catch {
                $findings.Add("$($otherVault): not written, $($_.Exception.Message)")
            }
            finally {
                Remove-SqlWizardSigningSecret -Name $probeName -Confirm:$false
            }
        }
        Write-PSFMessage -Level Warning -Message "Signing key vault check failed. $($findings -join ' | ')" -Tag 'SigningKey'
        throw [System.InvalidOperationException]::new("PSU's vault $vault did not return the stored signing key, so nothing was kept. Check the setting SqlInstallWizard.SigningKey.Vault. Ways of reading per vault: $($findings -join ' | ')")
    }
}
