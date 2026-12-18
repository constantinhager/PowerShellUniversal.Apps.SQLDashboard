function New-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Adds an environment or site profile, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Adds an environment profile to a
        customer, or a site profile to an environment profile, without
        settings; the page sets them one at a time afterwards. Needs the
        customer's Admin role or the PSU role Administrator (plan P30).

    .PARAMETER CustomerId
        ID of the customer that gets the environment profile.

    .PARAMETER EnvironmentProfileId
        ID of the environment profile that gets the site profile.

    .PARAMETER Name
        Name of the profile: 1 to 32 letters, digits, or hyphens, for example
        Prod or Frankfurt.

    .PARAMETER MediaMode
        How an environment's packages reach the setup media: Copy (the
        default) copies them to the node, CredSsp reads them from the share
        with delegated credentials.

    .EXAMPLE
        New-SqlWizardAppProfile -CustomerId $customer.Id -Name 'Prod'

        Adds the environment profile Prod to the customer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Environment')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory, ParameterSetName = 'Environment')]
        [string]
        $CustomerId,

        [Parameter(Mandatory, ParameterSetName = 'Site')]
        [string]
        $EnvironmentProfileId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter(ParameterSetName = 'Environment')]
        [ValidateSet('Copy', 'CredSsp')]
        [string]
        $MediaMode = 'Copy'
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $kind = $PSCmdlet.ParameterSetName
    if (-not $PSCmdlet.ShouldProcess($Name.Trim(), "Add $kind profile")) {
        return
    }

    if ($kind -eq 'Site') {
        New-SqlWizardProfile -Context $context -EnvironmentProfileId $EnvironmentProfileId -Name $Name.Trim() -Confirm:$false
    }
    else {
        New-SqlWizardProfile -Context $context -CustomerId $CustomerId -Name $Name.Trim() -MediaMode $MediaMode -Confirm:$false
    }
}