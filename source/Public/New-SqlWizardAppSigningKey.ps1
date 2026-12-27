function New-SqlWizardAppSigningKey {
    <#
    .SYNOPSIS
        Creates or rotates a signing key of a profile and returns it once.

    .DESCRIPTION
        Wraps New-SqlWizardSigningKey for the app (phase 2 plan P24, P51):
        the caller's identity comes from the app session. The key goes into
        PSU's secret vault inside the database transaction and is read back,
        so a key the vault does not keep is never recorded. The returned
        object carries the key in Secret; the profile editor shows it once,
        and PSU never shows it again. -Rotate lets the older keys retire
        within 7 days.

    .PARAMETER ProfileId
        ID of the profile that sets the manual channel and gets the key.

    .PARAMETER Rotate
        Lets the older active keys of the profile retire within 7 days.

    .EXAMPLE
        $key = New-SqlWizardAppSigningKey -ProfileId $profile.Id -Rotate -Confirm:$false

        Rotates the key of the profile and returns the new one.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $ProfileId,

        [Parameter()]
        [switch]
        $Rotate
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("profile $ProfileId", $(if ($Rotate) { 'Rotate the signing key' } else { 'Create a signing key' }))) {
        return
    }
    New-SqlWizardSigningKey -Context $context -ProfileId $ProfileId -Rotate:$Rotate -StoreSecret {
        param ($Name, $Value)
        Set-SqlWizardSigningSecret -Name $Name -Value $Value -Confirm:$false
    } -Confirm:$false
}
