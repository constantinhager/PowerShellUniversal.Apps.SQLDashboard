function Remove-SqlWizardSigningSecret {
    <#
    .SYNOPSIS
        Removes a signing key from PSU's secret vault.

    .DESCRIPTION
        Phase 2 plan P24: a revoked key is never accepted again, so its
        secret leaves PSU's vault. A secret that is gone already is no
        error; any other failure is written as a warning, because the key
        stays refused by its revocation either way.

    .PARAMETER Name
        Name of the secret variable, such as SqlWizardSigningKey_7C2E91.

    .EXAMPLE
        Remove-SqlWizardSigningSecret -Name 'SqlWizardSigningKey_7C2E91' -Confirm:$false

        Removes the secret of a revoked key.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [ValidatePattern('^SqlWizardSigningKey_[0-9A-F]{6}$')]
        [string]
        $Name
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Remove the signing key from PSU''s vault')) {
        return
    }
    try {
        $variable = Get-PSUVariable -Name $Name -ErrorAction SilentlyContinue
        if ($variable) {
            Remove-PSUVariable -Variable $variable -RemoveSecret -Confirm:$false -ErrorAction Stop
        }
    }
    catch {
        Write-PSFMessage -Level Warning -Message "The secret $Name was not removed from PSU's vault: $($_.Exception.Message)" -Tag 'SigningKey'
    }
}
