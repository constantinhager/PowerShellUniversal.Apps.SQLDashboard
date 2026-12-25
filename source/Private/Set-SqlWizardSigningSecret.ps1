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
        so a vault the app cannot read shows when the key is created.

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
    $stored = try { Get-SqlWizardSigningSecret -Name $Name } catch { $null }
    if ($stored -cne $Value) {
        Remove-SqlWizardSigningSecret -Name $Name -Confirm:$false
        throw [System.InvalidOperationException]::new("PSU's vault $vault did not return the stored signing key, so nothing was kept. Check the setting SqlInstallWizard.SigningKey.Vault.")
    }
}
