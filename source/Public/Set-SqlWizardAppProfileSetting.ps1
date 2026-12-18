function Set-SqlWizardAppProfileSetting {
    <#
    .SYNOPSIS
        Sets or removes settings of the baseline, an environment, or a site profile.

    .DESCRIPTION
        Called from the profile editor; the user comes from the app's $User
        and $Roles, never from a parameter. Converts each input with
        ConvertTo-SqlWizardProfileSettingValue, so it is stored as the wizard
        stores the answer of the same name, and writes the profile's settings
        in one step. Empty input removes a setting, so the layer above
        applies again. With -Values the editor saves all of its fields at
        once: each must be a setting the layer offers
        (Get-SqlWizardProfileSettingCatalog -Kind), and settings the editor
        does not show stay as they are. The values must pass the wizard's
        check of those answers. The baseline needs the PSU role
        Administrator; an environment or site profile the customer's Admin
        role or the PSU role Administrator (plan P30).

    .PARAMETER Kind
        Kind of the profile: Baseline, Environment, or Site.

    .PARAMETER Id
        ID of the environment or site profile. Not used for the baseline.

    .PARAMETER Name
        Name of the one setting to change, one of the wizard's answers, such
        as tcpPort.

    .PARAMETER Value
        New value of the one setting as the page read it: text, a Boolean, a
        list, or for an account a dictionary with type, name, and
        secretName. Empty or omitted removes the setting.

    .PARAMETER Values
        The fields of the profile editor, by setting name, as
        Get-SqlWizardAppProfileEditorInput reads them. An empty field
        removes its setting.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Environment -Id $profile.Id -Name 'maxDop' -Value '8'

        Sets max degree of parallelism 8 in the environment profile.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Site -Id $site.Id -Values (Get-SqlWizardAppProfileEditorInput -Kind Site)

        Saves every field of the site profile's editor.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'One')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind,

        [Parameter()]
        [string]
        $Id,

        [Parameter(Mandatory, ParameterSetName = 'One')]
        [string]
        $Name,

        [Parameter(ParameterSetName = 'One')]
        [AllowNull()]
        [System.Object]
        $Value,

        [Parameter(Mandatory, ParameterSetName = 'Many')]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Values
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState

    $changes = [ordered]@{}
    if ($PSCmdlet.ParameterSetName -eq 'One') {
        $changes[$Name] = ConvertTo-SqlWizardProfileSettingValue -Name $Name -Value $Value
    }
    else {
        $offered = @(Get-SqlWizardProfileSettingCatalog -Kind $Kind).Name
        foreach ($settingName in @($Values.Keys)) {
            if ([string]$settingName -cnotin $offered) {
                throw [System.ArgumentException]::new("A $($Kind.ToLowerInvariant()) profile does not offer the setting '$settingName'.")
            }
            $changes[[string]$settingName] = ConvertTo-SqlWizardProfileSettingValue -Name $settingName -Value $Values[$settingName]
        }
    }

    if ($Kind -eq 'Baseline') {
        $settings = (Get-SqlWizardBaselineProfile -Context $context).Settings
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw [System.ArgumentException]::new("Name the $Kind profile whose settings change.")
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
    foreach ($settingName in $changes.Keys) {
        if ($null -eq $changes[$settingName]) {
            $updated.Remove($settingName)
        }
        else {
            $updated[$settingName] = $changes[$settingName]
        }
    }

    $action = if ($PSCmdlet.ParameterSetName -eq 'Many') {
        "Save $($changes.Count) settings"
    }
    elseif ($null -eq $changes[$Name]) {
        "Remove setting $Name"
    }
    else {
        "Set $Name"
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