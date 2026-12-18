function Get-SqlWizardAppProfileEditor {
    <#
    .SYNOPSIS
        Reads what the profile editor of the app shows for one profile.

    .DESCRIPTION
        Returns the profile with one field per setting its layer offers, in
        wizard step order (phase 2 plan P16). A site offers what changes
        with the place, an environment the other settings, and the baseline
        every setting (Get-SqlWizardProfileSettingCatalog). Each field
        carries the value the profile sets, if any, and the value it
        inherits from the layer above with the name of that layer: a site
        inherits from its environment profile and then from the baseline,
        an environment from the baseline. CanEdit tells whether the caller
        may save: a PSU Administrator, or for a customer's profile the role
        <Customer>-Admin (plan P30). An environment profile also carries its
        MediaMode, Copy or CredSsp, which the editor shows with step 2; it is
        empty for the other layers. A profile of a customer the caller has
        no role for, or of a deactivated customer, is not found.

    .PARAMETER Kind
        The layer of the profile: Baseline, Environment, or Site.

    .PARAMETER Id
        The ID of the environment or site profile. Not used for the
        baseline, of which there is only one.

    .EXAMPLE
        Get-SqlWizardAppProfileEditor -Kind Site -Id $siteId

        Returns the site profile with its seven fields and the values each
        one inherits from its environment profile or the baseline.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind,

        [Parameter()]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $baselineSettings = (Get-SqlWizardBaselineProfile -Context $context).Settings
    $parentSettings = @{}
    $parentName = ''
    $mediaMode = ''

    if ($Kind -eq 'Baseline') {
        $name = 'Baseline'
        $path = 'Administration > Baseline profile'
        $settings = $baselineSettings
        $canEdit = [bool]$context.IsAdministrator
        $customerId = ''
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw [System.ArgumentException]::new("Name the $Kind profile to edit.")
        }
        $environmentProfiles = @(Get-SqlWizardProfile -Context $context)
        if ($Kind -eq 'Environment') {
            $environmentProfile = $environmentProfiles | Where-Object -Property Id -EQ $Id | Select-Object -First 1
            $target = $environmentProfile
        }
        else {
            $environmentProfile = $environmentProfiles | Where-Object -FilterScript { @($_.Sites | Where-Object -FilterScript { $null -ne $_ -and $_.Id -eq $Id }).Count -gt 0 } | Select-Object -First 1
            $target = @($environmentProfile.Sites) | Where-Object -FilterScript { $null -ne $_ -and $_.Id -eq $Id } | Select-Object -First 1
        }
        if (-not $target) {
            throw [System.Management.Automation.ItemNotFoundException]::new("$Kind profile '$Id' was not found, or you have no role for its customer.")
        }
        $name = $target.Name
        $settings = $target.Settings
        $customerId = $environmentProfile.CustomerId
        if ($Kind -eq 'Environment') {
            $mediaMode = [string]$environmentProfile.MediaMode
        }
        $path = "Profiles > $($environmentProfile.CustomerName) > $($environmentProfile.Name)"
        if ($Kind -eq 'Site') {
            $path = "$path > $name"
            $parentSettings = $environmentProfile.Settings
            $parentName = $environmentProfile.Name
        }
        $customer = Get-SqlWizardCustomer -Context $context | Where-Object -Property Id -EQ $customerId | Select-Object -First 1
        $canEdit = [bool]$customer.CanAdminister
    }

    $fields = foreach ($setting in Get-SqlWizardProfileSettingCatalog -Kind $Kind) {
        $inherited = ''
        $inheritedFrom = ''
        if ($Kind -eq 'Site' -and $parentSettings.Contains($setting.Name)) {
            $inherited = Format-SqlWizardProfileSettingValue -Value $parentSettings[$setting.Name]
            $inheritedFrom = $parentName
        }
        elseif ($Kind -ne 'Baseline' -and $baselineSettings.Contains($setting.Name)) {
            $inherited = Format-SqlWizardProfileSettingValue -Value $baselineSettings[$setting.Name]
            $inheritedFrom = 'baseline'
        }
        $setting | Select-Object -Property Step, StepTitle, Name, Label, Help, Kind, Choices -ExcludeProperty PSTypeName |
            Add-Member -NotePropertyMembers ([ordered]@{
                    IsSet         = $settings.Contains($setting.Name)
                    Value         = $settings[$setting.Name]
                    Inherited     = [string]$inherited
                    InheritedFrom = $inheritedFrom
                }) -PassThru
    }

    [pscustomobject]@{
        PSTypeName = 'SqlWizard.ProfileEditor'
        Kind       = $Kind
        Id         = [string]$Id
        Name       = $name
        CustomerId = $customerId
        Path       = $path
        CanEdit    = $canEdit
        MediaMode  = $mediaMode
        SetCount   = @($fields | Where-Object -Property IsSet).Count
        Fields     = @($fields)
    }
}