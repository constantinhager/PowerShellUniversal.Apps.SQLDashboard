function Get-SqlWizardAppSigningKey {
    <#
    .SYNOPSIS
        Returns the signing keys of a profile, or the keys that expire soon.

    .DESCRIPTION
        Wraps Get-SqlWizardSigningKey for the app (phase 2 plan P24, P51):
        the caller's identity comes from the app session, never from a
        parameter. With -ProfileId it returns the metadata of the profile's
        keys for the card Verification of the profile editor; without it the
        keys of the customers the caller administers that expire within 14
        days, for the warning on the start page. The key itself is never
        returned.

    .PARAMETER ProfileId
        ID of the profile whose keys to return, newest first.

    .EXAMPLE
        Get-SqlWizardAppSigningKey -ProfileId $profile.Id

        Returns the keys of the profile.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $ProfileId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if ($ProfileId) {
        Get-SqlWizardSigningKey -Context $context -ProfileId $ProfileId
    }
    else {
        Get-SqlWizardSigningKey -Context $context
    }
}
