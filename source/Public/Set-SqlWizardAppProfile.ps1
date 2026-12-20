function Set-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Renames a profile, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Renames a profile; the name stays
        unique within its layer (phase 2 plan P33). The settings change in
        the profile editor through Set-SqlWizardAppProfileSetting. Needs the
        customer's Admin role or the PSU role Administrator (plan P30).

    .PARAMETER Id
        ID of the profile to rename.

    .PARAMETER Name
        New name of the profile: 1 to 32 letters, digits, or hyphens.

    .EXAMPLE
        Set-SqlWizardAppProfile -Id $profile.Id -Name 'Production'

        Renames the profile to Production.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("profile $Id", 'Rename profile')) {
        return
    }
    Set-SqlWizardProfile -Context $context -Id $Id -Name $Name.Trim() -Confirm:$false
}
