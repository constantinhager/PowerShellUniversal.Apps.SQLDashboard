function Get-SqlWizardAppProfileEditor {
    <#
    .SYNOPSIS
        Reads what the profile editor of the app shows for one profile.

    .DESCRIPTION
        Returns the baseline or a profile of a customer's layer with one
        field per setting of Get-SqlWizardProfileSettingCatalog, in wizard
        step order; every profile offers every setting (phase 2 plan P16,
        P33). Each field carries the value the profile sets, if any, and for
        a profile the value of the baseline. What the other layers add
        depends on the profiles a definition chooses, so the editor does not
        show it. CanEdit tells whether the caller may save: a PSU
        Administrator, or for a customer's profile the role <Customer>-Admin
        (plan P30). A profile of a customer the caller has no role for, or of
        a deactivated customer, is not found.

    .PARAMETER Kind
        Baseline for the baseline of the service, Profile for a profile of a
        customer's layer.

    .PARAMETER Id
        The ID of the profile. Not used for the baseline, of which there is
        only one.

    .EXAMPLE
        Get-SqlWizardAppProfileEditor -Kind Profile -Id $profileId

        Returns the profile with every setting and the baseline value of each.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Profile')]
        [string]
        $Kind,

        [Parameter()]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $baselineSettings = (Get-SqlWizardBaselineProfile -Context $context).Settings

    if ($Kind -eq 'Baseline') {
        $name = 'Baseline'
        $layerName = ''
        $path = 'Administration > Baseline profile'
        $settings = $baselineSettings
        $canEdit = [bool]$context.IsAdministrator
        $customerId = ''
    }
    else {
        if ([string]::IsNullOrWhiteSpace($Id)) {
            throw [System.ArgumentException]::new('Name the profile to edit.')
        }
        $target = Get-SqlWizardProfile -Context $context -Id $Id
        if (-not $target) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$Id' was not found, or you have no role for its customer.")
        }
        $name = $target.Name
        $layerName = $target.LayerName
        $settings = $target.Settings
        $customerId = $target.CustomerId
        $path = "Profiles > $($target.CustomerName) > $layerName > $name"
        $customer = Get-SqlWizardCustomer -Context $context | Where-Object -Property Id -EQ $customerId | Select-Object -First 1
        $canEdit = [bool]$customer.CanAdminister
    }

    $fields = foreach ($setting in Get-SqlWizardProfileSettingCatalog) {
        $inherited = ''
        $inheritedFrom = ''
        if ($Kind -ne 'Baseline' -and $baselineSettings.Contains($setting.Name)) {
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
        LayerName  = $layerName
        CustomerId = $customerId
        Path       = $path
        CanEdit    = $canEdit
        SetCount   = @($fields | Where-Object -Property IsSet).Count
        Fields     = @($fields)
    }
}
