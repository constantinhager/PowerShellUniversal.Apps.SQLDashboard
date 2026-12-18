# Customer > Profiles, the profile editor, and Administration > Baseline profile (phase 2 plan P16, P29, P30).
# The editor comes from a module function, so its click handlers, which run in another runspace, can call it.
New-UDPage -Name 'Profiles' -Url '/profiles' -Content {
    $customers = @(Get-SqlWizardAppCustomer)
    if ($customers.Count -eq 0) {
        New-UDAlert -Severity 'info' -Text 'You have no role for a customer, so there are no profiles to show.'
        return
    }
    # A member of one customer sees that customer only; a selector appears for someone with several (plan P29).
    if (-not $Session:SqlWizardProfileCustomerId -or $Session:SqlWizardProfileCustomerId -notin $customers.Id) {
        $Session:SqlWizardProfileCustomerId = $customers[0].Id
    }

    New-UDCard -Content {
        New-UDTypography -Text 'Profiles' -Variant 'h5'
        New-UDTypography -Text 'Defaults of the wizard in layers: the baseline of the whole service, then the environment profile, such as Dev or Prod, then the site profile, such as a data center or a domain. An install definition overrides them all. Changes apply to the next version a definition saves; saved versions keep what they were saved with.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
        if ($customers.Count -gt 1) {
            New-UDSelect -Id 'profileCustomer' -Label 'Customer' -Variant 'outlined' -DefaultValue $Session:SqlWizardProfileCustomerId -Option {
                foreach ($customer in $customers) {
                    New-UDSelectOption -Name $customer.Name -Value $customer.Id
                }
            } -OnChange {
                $Session:SqlWizardProfileCustomerId = $EventData
                Sync-UDElement -Id 'profilesView'
            }
        }
    }

    New-UDDynamic -Id 'profilesView' -Content {
        $customer = Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Id -eq $Session:SqlWizardProfileCustomerId } | Select-Object -First 1
        if (-not $customer) {
            New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you have no role for it.'
            return
        }
        $canEdit = [bool]$customer.CanAdminister
        $profileCustomerId = $customer.Id
        $profileCustomerName = $customer.Name

        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDIcon -Icon 'Building' -Style @{ color = '#1f3a5f' }
                    New-UDTypography -Text "Environment profiles of $profileCustomerName" -Variant 'h6'
                    New-UDChip -Label $(if ($canEdit) { 'You can edit' } else { 'View only' }) -Size 'small' -Variant 'outlined'
                }
                if ($canEdit) {
                    New-UDButton -Text '+ Environment profile' -Variant 'contained' -OnClick {
                        Show-UDModal -Header { New-UDTypography -Text "New environment profile for $profileCustomerName" -Variant 'h6' } -Content {
                            New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                New-UDTextbox -Id 'newEnvironmentName' -Label 'Name' -Variant 'outlined' -HelperText 'Letters, digits, and hyphens, for example Prod' -FullWidth
                                New-UDSelect -Id 'newEnvironmentMedia' -Label 'Setup media' -Variant 'outlined' -DefaultValue 'Copy' -FullWidth -Option {
                                    New-UDSelectOption -Name 'Copy the media to the node (default)' -Value 'Copy'
                                    New-UDSelectOption -Name 'Read the media from the share with CredSSP' -Value 'CredSsp'
                                }
                                New-UDTypography -Text 'You set the settings after adding the profile, in its editor.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                            }
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Add and edit settings' -Variant 'contained' -OnClick {
                                try {
                                    $created = New-SqlWizardAppProfile -CustomerId $profileCustomerId -Name ([string](Get-UDElement -Id 'newEnvironmentName').value) -MediaMode ([string](Get-UDElement -Id 'newEnvironmentMedia').value) -Confirm:$false
                                    Show-UDToast -Message "Added the environment profile $($created.Name)."
                                    Hide-UDModal
                                    Invoke-UDRedirect -Url "/profile-settings/environment/$($created.Id)"
                                }
                                catch {
                                    Show-UDToast -Message "The profile was not added: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            }
            if (-not $canEdit) {
                New-UDTypography -Text "Only the role $profileCustomerName-Admin or a PSU Administrator changes these profiles." -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
        }

        $environmentProfiles = @(Get-SqlWizardAppProfile -CustomerId $profileCustomerId)
        if ($environmentProfiles.Count -eq 0) {
            New-UDAlert -Severity 'info' -Text "$profileCustomerName has no environment profiles yet, so the baseline and the wizard answers apply."
            return
        }

        $settingsButtonText = if ($canEdit) { 'Edit settings' } else { 'View settings' }
        foreach ($environmentProfile in $environmentProfiles) {
            $environmentId = $environmentProfile.Id
            $environmentName = $environmentProfile.Name
            $environmentMedia = $environmentProfile.MediaMode

            New-UDCard -Content {
                New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                    New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                        New-UDTypography -Text $environmentName -Variant 'h6'
                        New-UDChip -Label "Media: $environmentMedia" -Size 'small' -Variant 'outlined'
                        New-UDChip -Label $(if ($environmentProfile.SettingCount) { "$($environmentProfile.SettingCount) settings" } else { 'no settings' }) -Size 'small' -Color 'primary' -Variant 'outlined'
                        New-UDChip -Label "$($environmentProfile.DefinitionCount) definition(s)" -Size 'small' -Variant 'outlined'
                    }
                    New-UDStack -Direction 'row' -Spacing 1 -Children {
                        New-UDButton -Text $settingsButtonText -Variant 'contained' -Size 'small' -OnClick { Invoke-UDRedirect -Url "/profile-settings/environment/$environmentId" }
                        if ($canEdit) {
                            New-UDButton -Text 'Name and media' -Variant 'outlined' -Size 'small' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "Name and media of $environmentName" -Variant 'h6' } -Content {
                                    New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                        New-UDTextbox -Id 'editEnvironmentName' -Label 'Name' -Variant 'outlined' -Value $environmentName -FullWidth
                                        New-UDSelect -Id 'editEnvironmentMedia' -Label 'Setup media' -Variant 'outlined' -DefaultValue $environmentMedia -FullWidth -Option {
                                            New-UDSelectOption -Name 'Copy the media to the node' -Value 'Copy'
                                            New-UDSelectOption -Name 'Read the media from the share with CredSSP' -Value 'CredSsp'
                                        }
                                    }
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                        try {
                                            $saved = Set-SqlWizardAppProfile -Kind Environment -Id $environmentId -Name ([string](Get-UDElement -Id 'editEnvironmentName').value) -MediaMode ([string](Get-UDElement -Id 'editEnvironmentMedia').value) -Confirm:$false
                                            Show-UDToast -Message "Saved the environment profile $($saved.Name)."
                                            Hide-UDModal
                                            Sync-UDElement -Id 'profilesView'
                                        }
                                        catch {
                                            Show-UDToast -Message "The profile was not saved: $($_.Exception.Message)" -Duration 10000
                                        }
                                    }
                                }
                            }
                            New-UDButton -Text '+ Site' -Variant 'outlined' -Size 'small' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "New site profile in $environmentName" -Variant 'h6' } -Content {
                                    New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                        New-UDTextbox -Id 'newSiteName' -Label 'Name' -Variant 'outlined' -HelperText 'A data center, network, or domain, for example Frankfurt' -FullWidth
                                        New-UDTypography -Text 'You set the settings after adding the site, in its editor.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                                    }
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Add and edit settings' -Variant 'contained' -OnClick {
                                        try {
                                            $created = New-SqlWizardAppProfile -EnvironmentProfileId $environmentId -Name ([string](Get-UDElement -Id 'newSiteName').value) -Confirm:$false
                                            Show-UDToast -Message "Added the site profile $($created.Name)."
                                            Hide-UDModal
                                            Invoke-UDRedirect -Url "/profile-settings/site/$($created.Id)"
                                        }
                                        catch {
                                            Show-UDToast -Message "The site profile was not added: $($_.Exception.Message)" -Duration 10000
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if ($environmentProfile.SettingSummary) {
                    New-UDTypography -Text $environmentProfile.SettingSummary -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '6px' }
                }

                foreach ($site in @($environmentProfile.Sites | Where-Object -FilterScript { $null -ne $_ })) {
                    $siteId = $site.Id
                    $siteName = $site.Name
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '12px'; paddingLeft = '14px'; borderLeft = '3px solid #c5d3e3' } } -Content {
                        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                                New-UDIcon -Icon 'LocationDot' -Style @{ color = '#1f3a5f' }
                                New-UDTypography -Text "Site $siteName" -Variant 'subtitle1'
                                New-UDChip -Label $(if ($site.SettingCount) { "$($site.SettingCount) settings" } else { 'no settings' }) -Size 'small' -Color 'primary' -Variant 'outlined'
                                New-UDChip -Label "$($site.DefinitionCount) definition(s)" -Size 'small' -Variant 'outlined'
                            }
                            New-UDStack -Direction 'row' -Spacing 1 -Children {
                                New-UDButton -Text $settingsButtonText -Variant 'outlined' -Size 'small' -OnClick { Invoke-UDRedirect -Url "/profile-settings/site/$siteId" }
                                if ($canEdit) {
                                    New-UDButton -Text 'Rename' -Variant 'text' -Size 'small' -OnClick {
                                        Show-UDModal -Header { New-UDTypography -Text "Rename site $siteName" -Variant 'h6' } -Content {
                                            New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                                New-UDTextbox -Id 'editSiteName' -Label 'Name' -Variant 'outlined' -Value $siteName -FullWidth
                                            }
                                        } -Footer {
                                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                            New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                                try {
                                                    $saved = Set-SqlWizardAppProfile -Kind Site -Id $siteId -Name ([string](Get-UDElement -Id 'editSiteName').value) -Confirm:$false
                                                    Show-UDToast -Message "Renamed the site profile to $($saved.Name)."
                                                    Hide-UDModal
                                                    Sync-UDElement -Id 'profilesView'
                                                }
                                                catch {
                                                    Show-UDToast -Message "The site profile was not renamed: $($_.Exception.Message)" -Duration 10000
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if ($site.SettingSummary) {
                            New-UDTypography -Text $site.SettingSummary -Variant 'body2' -Sx @{ color = 'text.secondary' }
                        }
                    }
                }
            }
        }
    }
}

# One page per profile: the editor with a card per wizard step (plan P16). The navigation does not list it.
New-UDPage -Name 'Profile settings' -Url '/profile-settings/:profileKind/:profileId' -Content {
    $kind = switch ($profileKind) {
        'environment' { 'Environment' }
        'site' { 'Site' }
        default { '' }
    }
    if (-not $kind) {
        New-UDAlert -Severity 'error' -Text 'This page shows an environment or a site profile.'
        return
    }
    try {
        $editor = Get-SqlWizardAppProfileEditor -Kind $kind -Id $profileId
    }
    catch {
        New-UDAlert -Severity 'error' -Text $_.Exception.Message
        New-UDButton -Text 'Back to the profiles' -Variant 'text' -OnClick { Invoke-UDRedirect -Url '/profiles' }
        return
    }
    $Session:SqlWizardProfileCustomerId = $editor.CustomerId
    Show-SqlWizardAppProfileEditor -Editor $editor -BackUrl '/profiles'
}

New-UDPage -Name 'Baseline profile' -Url '/baseline-profile' -Role 'Administrator' -Content {
    New-UDDynamic -Id 'baselineView' -Content {
        $baseline = Get-SqlWizardAppBaselineProfile
        Show-SqlWizardAppProfileEditor -Editor (Get-SqlWizardAppProfileEditor -Kind Baseline) -RefreshId 'baselineView'
        if ($baseline.UpdatedBy) {
            New-UDTypography -Text "Last changed by $($baseline.UpdatedBy) at $($baseline.UpdatedAt) (UTC)." -Variant 'caption'
        }
    }
}
