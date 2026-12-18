function Show-SqlWizardAppProfileSettingTable {
    <#
    .SYNOPSIS
        Returns the table of a profile's settings, for the profiles pages.

    .DESCRIPTION
        Called while the profiles page and the baseline profile page render.
        Returns the settings the profile holds, in wizard step order, with
        the baseline value each one overrides. For an editor every row gets
        Edit and Remove, and a button below adds a setting; both open
        Show-SqlWizardAppProfileSettingDialog. A profile without settings
        gets a line saying that the layers below apply. A module function,
        so a page can use it inside any refreshable element.

    .PARAMETER Kind
        Kind of the profile: Baseline, Environment, or Site.

    .PARAMETER ProfileId
        ID of the environment or site profile; empty for the baseline.

    .PARAMETER ProfileName
        Name of the profile, shown in the dialogs.

    .PARAMETER Settings
        Settings the profile holds.

    .PARAMETER BaselineSettings
        Settings of the baseline, shown next to the profile's. Not used for
        the baseline itself.

    .PARAMETER CanEdit
        Whether the user may change the profile.

    .PARAMETER RefreshId
        ID of the element to refresh after a change.

    .EXAMPLE
        Show-SqlWizardAppProfileSettingTable -Kind Environment -ProfileId $p.Id -ProfileName $p.Name -Settings $p.Settings -CanEdit $p.CanEdit -RefreshId 'profilesView'

        Returns the settings table of an environment profile.

    .OUTPUTS
        System.Object
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside the click handlers, which PSU runs later.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('Baseline', 'Environment', 'Site')]
        [string]
        $Kind,

        [Parameter()]
        [string]
        $ProfileId,

        [Parameter(Mandatory)]
        [string]
        $ProfileName,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings,

        [Parameter()]
        [System.Collections.IDictionary]
        $BaselineSettings = @{},

        [Parameter()]
        [bool]
        $CanEdit,

        [Parameter(Mandatory)]
        [string]
        $RefreshId
    )

    $catalog = @(Get-SqlWizardProfileSettingCatalog)
    $rows = @(foreach ($setting in $catalog) {
            if (-not $Settings.Contains($setting.Name)) {
                continue
            }
            [pscustomobject]@{
                Step     = $setting.Step
                Label    = $setting.Label
                Value    = Format-SqlWizardProfileSettingValue -Value $Settings[$setting.Name]
                Baseline = if ($Kind -ne 'Baseline' -and $BaselineSettings.Contains($setting.Name)) { Format-SqlWizardProfileSettingValue -Value $BaselineSettings[$setting.Name] } else { '' }
                # The action column needs a property of its own: PSU keys table columns by property.
                Name     = $setting.Name
            }
        })

    if ($rows.Count -eq 0) {
        $below = if ($Kind -eq 'Baseline') { 'the wizard answers apply' } else { 'the layers below and the wizard answers apply' }
        New-UDTypography -Text "No settings: $below." -Variant 'body2'
    }
    else {
        $columns = @(
            New-UDTableColumn -Property 'Step' -Title 'Step'
            New-UDTableColumn -Property 'Label' -Title 'Setting'
            New-UDTableColumn -Property 'Value' -Title 'Value'
            if ($Kind -ne 'Baseline') {
                New-UDTableColumn -Property 'Baseline' -Title 'Baseline value'
            }
            if ($CanEdit) {
                New-UDTableColumn -Property 'Name' -Title ' ' -OnRender {
                    $rowSetting = $EventData.Name
                    $rowLabel = $EventData.Label
                    $rowValue = $Settings[$rowSetting]
                    New-UDButton -Text 'Edit' -Variant 'outlined' -Size 'small' -Style @{ marginRight = '8px' } -OnClick {
                        Show-SqlWizardAppProfileSettingDialog -Kind $Kind -ProfileId $ProfileId -ProfileName $ProfileName -SettingName $rowSetting -CurrentValue $rowValue -RefreshId $RefreshId
                    }
                    New-UDButton -Text 'Remove' -Variant 'outlined' -Size 'small' -Color 'error' -OnClick {
                        try {
                            $null = Set-SqlWizardAppProfileSetting -Kind $Kind -Id $ProfileId -Name $rowSetting -Value $null -Confirm:$false
                            Show-UDToast -Message "Removed $rowLabel from $ProfileName; the layer below applies again."
                            Sync-UDElement -Id $RefreshId
                        }
                        catch {
                            Show-UDToast -Message "$rowLabel was not removed: $($_.Exception.Message)" -Duration 10000
                        }
                    }
                }
            }
        )
        New-UDTable -Data $rows -Dense -RemoveCard -Columns $columns
    }

    if ($CanEdit) {
        $unsetSettings = @($catalog | Where-Object -FilterScript { -not $Settings.Contains($_.Name) })
        New-UDButton -Text '+ Add setting' -Variant 'text' -Size 'small' -OnClick {
            Show-UDModal -Header { New-UDTypography -Text "Add a setting to $ProfileName" -Variant 'h6' } -Content {
                New-UDSelect -Id 'profileNewSetting' -Label 'Setting' -Variant 'outlined' -FullWidth -Option {
                    foreach ($setting in $unsetSettings) {
                        New-UDSelectOption -Name "Step $($setting.Step): $($setting.Label)" -Value $setting.Name
                    }
                }
            } -Footer {
                New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                New-UDButton -Text 'Next' -Variant 'contained' -OnClick {
                    $chosen = [string](Get-UDElement -Id 'profileNewSetting').value
                    if (-not $chosen) {
                        Show-UDToast -Message 'Choose a setting.'
                        return
                    }
                    Show-SqlWizardAppProfileSettingDialog -Kind $Kind -ProfileId $ProfileId -ProfileName $ProfileName -SettingName $chosen -RefreshId $RefreshId
                }
            }
        }
    }
}