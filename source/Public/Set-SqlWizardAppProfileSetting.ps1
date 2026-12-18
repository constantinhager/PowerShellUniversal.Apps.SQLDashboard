function Set-SqlWizardAppProfileSetting {
    <#
    .SYNOPSIS
        Sets or removes one setting of the baseline, an environment, or a site profile.

    .DESCRIPTION
        Called from the profiles pages; the user comes from the app's $User
        and $Roles, never from a parameter. Converts the input with
        ConvertTo-SqlWizardProfileSettingValue, so it is stored as the wizard
        stores the answer of the same name, and writes the profile's settings
        with this one changed. Empty input removes the setting, so the layer
        below applies again. The new value must pass the wizard's check of
        that answer. The baseline needs the PSU role Administrator; an
        environment or site profile the customer's Admin role or the PSU
        role Administrator (plan P30).

    .PARAMETER Kind
        Kind of the profile: Baseline, Environment, or Site.

    .PARAMETER Id
        ID of the environment or site profile. Not used for the baseline.

    .PARAMETER Name
        Name of the setting, one of the wizard's answers, such as tcpPort.

    .PARAMETER Value
        New value as the page read it: text, a Boolean, a list, or for an
        account a dictionary with type, name, and secretName. Empty or
        omitted removes the setting.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Environment -Id $profile.Id -Name 'maxDop' -Value '8'

        Sets max degree of parallelism 8 in the environment profile.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind,

        [Parameter()]
        [string]
        $Id,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $Value
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $newValue = ConvertTo-SqlWizardProfileSettingValue -Name $Name -Value $Value

    if ($Kind -eq 'Baseline') {
        $settings = (Get-SqlWizardBaselineProfile -Context $context).Settings
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw [System.ArgumentException]::new("Name the $Kind profile whose setting changes.")
        }
        $environmentProfiles = @(Get-SqlWizardProfile -Context $context)
        $target = if ($Kind -eq 'Environment') {
            $environmentProfiles | Where-Object -Property Id -EQ $Id
        }
        else {
            $environmentProfiles.Sites | Where-Object -FilterScript { $null -ne $_ -and $_.Id -eq $Id }
        }
        if (-not $target) {
            throw [System.Management.Automation.ItemNotFoundException]::new("$Kind profile '$Id' was not found.")
        }
        $settings = $target.Settings
    }

    $updated = @{}
    foreach ($key in $settings.Keys) {
        $updated[$key] = $settings[$key]
    }
    $action = if ($null -eq $newValue) { "Remove setting $Name" } else { "Set $Name" }
    if ($null -eq $newValue) {
        $updated.Remove($Name)
    }
    else {
        $updated[$Name] = $newValue
    }

    if (-not $PSCmdlet.ShouldProcess("$Kind profile $Id", $action)) {
        return
    }
    if ($Kind -eq 'Baseline') {
        Set-SqlWizardBaselineProfile -Context $context -Settings $updated -Confirm:$false
    }
    else {
        Set-SqlWizardProfile -Context $context -Kind $Kind -Id $Id -Settings $updated -Confirm:$false
    }
}