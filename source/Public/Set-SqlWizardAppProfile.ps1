function Set-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Renames an environment or site profile or changes its media mode, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Changes only what the call names.
        Settings change one at a time through
        Set-SqlWizardAppProfileSetting. Needs the customer's Admin role or
        the PSU role Administrator (plan P30).

    .PARAMETER Kind
        Kind of the profile: Environment or Site.

    .PARAMETER Id
        ID of the environment or site profile to change.

    .PARAMETER Name
        New name: 1 to 32 letters, digits, or hyphens.

    .PARAMETER MediaMode
        New media mode of an environment profile: Copy or CredSsp.

    .EXAMPLE
        Set-SqlWizardAppProfile -Kind Environment -Id $profile.Id -Name 'Production'

        Renames the environment profile.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Environment', 'Site')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter()]
        [string]
        $Name,

        [Parameter()]
        [ValidateSet('Copy', 'CredSsp')]
        [string]
        $MediaMode
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $change = @{ Context = $context; Kind = $Kind; Id = $Id }
    if ($PSBoundParameters.ContainsKey('Name')) {
        $change['Name'] = $Name.Trim()
    }
    if ($PSBoundParameters.ContainsKey('MediaMode')) {
        $change['MediaMode'] = $MediaMode
    }
    if (-not $PSCmdlet.ShouldProcess("$Kind profile $Id", 'Change profile')) {
        return
    }
    Set-SqlWizardProfile @change -Confirm:$false
}