function Set-SqlWizardAppProfileSetting {
    <#
    .SYNOPSIS
        Sets or removes settings of the baseline or of a profile.

    .DESCRIPTION
        Called from the profile editor; the user comes from the app's $User
        and $Roles, never from a parameter. Converts each input with
        ConvertTo-SqlWizardProfileSettingValue, so it is stored as the wizard
        stores the answer of the same name, and writes the profile's settings
        in one step. Empty input removes a setting, so the layers before it
        apply again. With -Values the editor saves all of its fields at
        once: each must be a setting of Get-SqlWizardProfileSettingCatalog,
        which every profile offers (phase 2 plan P33). The values must pass
        the wizard's check of those answers. The baseline needs the PSU role
        Administrator; a customer's profile the customer's Admin role or the
        PSU role Administrator (plan P30). With -Policy the profile's rules are
        replaced in the same step (plan P34); without it the stored rules stay.

    .PARAMETER Kind
        Baseline for the baseline of the service, Profile for a profile of a
        customer's layer.

    .PARAMETER Id
        ID of the profile. Not used for the baseline.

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

    .PARAMETER Policy
        The rules of the profile, as Get-SqlWizardAppProfileEditorPolicy
        reads them from the editor; they replace the stored rules.

    .PARAMETER ExecutionMode
        The execution modes per owner team of a profile, as
        Get-SqlWizardAppProfileEditorMode reads them (phase 2 plan P43); they
        replace the stored ones. The baseline has none.

    .PARAMETER VerificationChannel
        The verification channel a profile sets (phase 2 plan P51): Manual,
        Direct, or empty for not set. The baseline has none.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Profile -Id $profile.Id -Name 'maxDop' -Value '8'

        Sets max degree of parallelism 8 in the profile.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Profile -Id $profile.Id -Values (Get-SqlWizardAppProfileEditorInput)

        Saves every field of the profile's editor.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'One')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Profile')]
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
        $Values,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Policy,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $ExecutionMode,

        [Parameter()]
        [AllowEmptyString()]
        [ValidateSet('', 'Manual', 'Direct')]
        [string]
        $VerificationChannel
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if ($Kind -eq 'Baseline' -and $PSBoundParameters.ContainsKey('VerificationChannel')) {
        throw [System.ArgumentException]::new('The baseline has no verification channel: a customer profile sets it, and without one the channel is Manual upload.')
    }
    if ($Kind -eq 'Baseline' -and $PSBoundParameters.ContainsKey('ExecutionMode')) {
        throw [System.ArgumentException]::new('The baseline has no execution modes: owner teams belong to a customer, and the baseline runs every step as Execute.')
    }

    $changes = [ordered]@{}
    if ($PSCmdlet.ParameterSetName -eq 'One') {
        $changes[$Name] = ConvertTo-SqlWizardProfileSettingValue -Name $Name -Value $Value
    }
    else {
        $offered = @(Get-SqlWizardProfileSettingCatalog).Name
        foreach ($settingName in @($Values.Keys)) {
            if ([string]$settingName -cnotin $offered) {
                throw [System.ArgumentException]::new("A profile does not offer the setting '$settingName'.")
            }
            $changes[[string]$settingName] = ConvertTo-SqlWizardProfileSettingValue -Name $settingName -Value $Values[$settingName]
        }
    }

    if ($Kind -eq 'Baseline') {
        $settings = (Get-SqlWizardBaselineProfile -Context $context).Settings
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw [System.ArgumentException]::new('Name the profile whose settings change.')
        }
        $target = Get-SqlWizardProfile -Context $context -Id $Id
        if (-not $target) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$Id' was not found.")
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
    $targetName = if ($Kind -eq 'Baseline') { 'Baseline profile' } else { "Profile $Id" }
    if (-not $PSCmdlet.ShouldProcess($targetName, $action)) {
        return
    }
    $write = @{ Context = $context; Settings = $updated; Confirm = $false }
    if ($PSBoundParameters.ContainsKey('Policy')) {
        $write['Policy'] = @($Policy)
    }
    if ($PSBoundParameters.ContainsKey('ExecutionMode')) {
        $write['ExecutionMode'] = $ExecutionMode
    }
    if ($PSBoundParameters.ContainsKey('VerificationChannel')) {
        $write['VerificationChannel'] = $VerificationChannel
    }
    if ($Kind -eq 'Baseline') {
        Set-SqlWizardBaselineProfile @write
    }
    else {
        Set-SqlWizardProfile -Id $Id @write
    }
}