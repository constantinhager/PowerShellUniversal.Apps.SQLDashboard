function Revoke-SqlWizardAppSigningKey {
    <#
    .SYNOPSIS
        Revokes a signing key and removes it from PSU's secret vault.

    .DESCRIPTION
        Wraps Revoke-SqlWizardSigningKey for the app (phase 2 plan P24): the
        caller's identity comes from the app session. PSU refuses every
        result the key signs from now on, and the key's secret leaves PSU's
        vault, as nothing needs it any more.

    .PARAMETER KeyId
        ID of the key to revoke, such as k-7C2E91.

    .EXAMPLE
        Revoke-SqlWizardAppSigningKey -KeyId 'k-7C2E91' -Confirm:$false

        Revokes the key and returns it with the status Revoked.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $KeyId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($KeyId, 'Revoke the signing key')) {
        return
    }
    $key = Revoke-SqlWizardSigningKey -Context $context -KeyId $KeyId -Confirm:$false
    if ($key) {
        Remove-SqlWizardSigningSecret -Name $key.SecretName -Confirm:$false
    }
    $key
}
