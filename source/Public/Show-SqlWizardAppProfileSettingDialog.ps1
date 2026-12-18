function Show-SqlWizardAppProfileSettingDialog {
    <#
    .SYNOPSIS
        Opens the dialog that sets one setting of a profile, for the profiles pages.

    .DESCRIPTION
        Called from the buttons of the profiles page and the baseline profile
        page. Shows the input the setting's kind needs: a text box, a choice,
        check boxes for a list of fixed choices, a text box with one entry
        per line, a check box, or the type, name, and secret of a service
        account. Save passes the input to Set-SqlWizardAppProfileSetting,
        which checks it as the wizard does, and then refreshes the element
        that shows the profile. A module function, so a page's click handler
        can call it by name in any runspace.

    .PARAMETER Kind
        Kind of the profile: Baseline, Environment, or Site.

    .PARAMETER ProfileId
        ID of the environment or site profile; empty for the baseline.

    .PARAMETER ProfileName
        Name of the profile, shown in the dialog.

    .PARAMETER SettingName
        Name of the setting, one of the wizard's answers.

    .PARAMETER CurrentValue
        Value the profile holds now, or $null for a new setting.

    .PARAMETER RefreshId
        ID of the element to refresh after a save.

    .EXAMPLE
        Show-SqlWizardAppProfileSettingDialog -Kind Environment -ProfileId $id -ProfileName 'Prod' -SettingName 'tcpPort' -RefreshId 'profilesView'

        Opens the dialog for the TCP port of the profile Prod.

    .OUTPUTS
        None
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside the Save click handler, which PSU runs later.')]
    [CmdletBinding()]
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
        [string]
        $SettingName,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $CurrentValue,

        [Parameter(Mandatory)]
        [string]
        $RefreshId
    )

    $setting = Get-SqlWizardProfileSettingCatalog -Name $SettingName
    if (-not $setting) {
        throw [System.ArgumentException]::new("A profile cannot set '$SettingName': it is not an answer of the wizard.")
    }
    $settingKind = $setting.Kind
    $choices = @($setting.Choices)
    $settingLabel = $setting.Label
    $account = if ($CurrentValue -is [System.Collections.IDictionary]) { $CurrentValue } else { @{ type = 'Gmsa' } }

    Show-UDModal -Header { New-UDTypography -Text "$settingLabel in $ProfileName" -Variant 'h6' } -Content {
        New-UDTypography -Text "Wizard step $($setting.Step), answer $SettingName. The value is checked as in the wizard step." -Variant 'body2' -GutterBottom
        switch ($settingKind) {
            'Boolean' {
                New-UDCheckBox -Id 'profileSettingValue' -Label $settingLabel -Checked ([bool]$CurrentValue)
            }
            'Choice' {
                New-UDSelect -Id 'profileSettingValue' -Label $settingLabel -Variant 'outlined' -DefaultValue ([string]$CurrentValue) -FullWidth -Option {
                    foreach ($choice in $choices) {
                        New-UDSelectOption -Name $choice -Value $choice
                    }
                }
            }
            'ChoiceList' {
                foreach ($choice in $choices) {
                    New-UDCheckBox -Id "profileSettingChoice-$choice" -Label $choice -Checked ($choice -in @($CurrentValue))
                }
            }
            'List' {
                New-UDTextbox -Id 'profileSettingValue' -Label $settingLabel -Value (@($CurrentValue | Where-Object -FilterScript { $_ }) -join "`n") -Multiline -Rows 4 -HelperText 'One entry per line' -FullWidth
            }
            'Account' {
                New-UDSelect -Id 'profileSettingAccountType' -Label 'Account type' -Variant 'outlined' -DefaultValue ([string]$account['type']) -FullWidth -Option {
                    New-UDSelectOption -Name 'gMSA' -Value 'Gmsa'
                    New-UDSelectOption -Name 'Domain user: password from a secret' -Value 'DomainUser'
                    New-UDSelectOption -Name 'Virtual account (standalone only)' -Value 'Virtual'
                }
                New-UDTextbox -Id 'profileSettingAccountName' -Label 'Account name' -Value ([string]$account['name']) -HelperText 'DOMAIN\name$ for a gMSA, DOMAIN\name for a domain user; not used for a virtual account' -FullWidth
                New-UDTextbox -Id 'profileSettingAccountSecret' -Label 'Password secret' -Value ([string]$account['secretName']) -HelperText 'Only for a domain user: the name of the secret that holds the password' -FullWidth
            }
            default {
                New-UDTextbox -Id 'profileSettingValue' -Label $settingLabel -Value ([string]$CurrentValue) -FullWidth
            }
        }
    } -Footer {
        New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
        New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
            $newValue = switch ($settingKind) {
                'Boolean' { [bool](Get-UDElement -Id 'profileSettingValue').checked }
                'ChoiceList' {
                    , @(foreach ($choice in $choices) {
                            if ((Get-UDElement -Id "profileSettingChoice-$choice").checked) { $choice }
                        })
                }
                'Account' {
                    @{
                        type       = [string](Get-UDElement -Id 'profileSettingAccountType').value
                        name       = [string](Get-UDElement -Id 'profileSettingAccountName').value
                        secretName = [string](Get-UDElement -Id 'profileSettingAccountSecret').value
                    }
                }
                default { [string](Get-UDElement -Id 'profileSettingValue').value }
            }
            try {
                $null = Set-SqlWizardAppProfileSetting -Kind $Kind -Id $ProfileId -Name $SettingName -Value $newValue -Confirm:$false
                Show-UDToast -Message "Saved $settingLabel in $ProfileName."
                Hide-UDModal
                Sync-UDElement -Id $RefreshId
            }
            catch {
                Show-UDToast -Message "$settingLabel was not saved: $($_.Exception.Message)" -Duration 10000
            }
        }
    }
}