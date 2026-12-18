# Customer > Profiles and Administration > Baseline profile (phase 2 plan P16, P29, P30).
# The settings tables and their dialogs come from module functions, so every refreshable element and click handler can call them.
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
        New-UDTypography -Text 'Profiles hold the defaults of the wizard in layers: the baseline of the whole service, then the environment profile, such as Dev or Prod, then the site profile, such as a data center or a domain. A layer overrides the one before it; an install definition overrides them all. Changes apply to the next version a definition saves; saved versions keep what they were saved with.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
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
        $baselineSettings = (Get-SqlWizardAppBaselineProfile).Settings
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
                            New-UDTextbox -Id 'newEnvironmentName' -Label 'Name' -HelperText 'Letters, digits, and hyphens, for example Prod' -FullWidth
                            New-UDSelect -Id 'newEnvironmentMedia' -Label 'Setup media' -Variant 'outlined' -DefaultValue 'Copy' -FullWidth -Option {
                                New-UDSelectOption -Name 'Copy the media to the node (default)' -Value 'Copy'
                                New-UDSelectOption -Name 'Read the media from the share with CredSSP' -Value 'CredSsp'
                            }
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                                try {
                                    $created = New-SqlWizardAppProfile -CustomerId $profileCustomerId -Name ([string](Get-UDElement -Id 'newEnvironmentName').value) -MediaMode ([string](Get-UDElement -Id 'newEnvironmentMedia').value) -Confirm:$false
                                    Show-UDToast -Message "Added the environment profile $($created.Name)."
                                    Hide-UDModal
                                    Sync-UDElement -Id 'profilesView'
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

        foreach ($environmentProfile in $environmentProfiles) {
            $environmentId = $environmentProfile.Id
            $environmentName = $environmentProfile.Name
            $environmentMedia = $environmentProfile.MediaMode
            $environmentRefreshId = "profileEnvironment-$environmentId"

            New-UDCard -Content {
                New-UDDynamic -Id $environmentRefreshId -Content {
                    $current = @(Get-SqlWizardAppProfile -CustomerId $profileCustomerId) | Where-Object -Property Id -EQ $environmentId | Select-Object -First 1
                    if (-not $current) {
                        return
                    }
                    New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                        New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                            New-UDTypography -Text $current.Name -Variant 'h6'
                            New-UDChip -Label "Media: $($current.MediaMode)" -Size 'small' -Variant 'outlined'
                            New-UDChip -Label "$($current.DefinitionCount) definition(s)" -Size 'small' -Variant 'outlined'
                        }
                        if ($canEdit) {
                            New-UDStack -Direction 'row' -Spacing 1 -Children {
                                New-UDButton -Text 'Edit' -Variant 'outlined' -Size 'small' -OnClick {
                                    Show-UDModal -Header { New-UDTypography -Text "Edit $environmentName" -Variant 'h6' } -Content {
                                        New-UDTextbox -Id 'editEnvironmentName' -Label 'Name' -Value $environmentName -FullWidth
                                        New-UDSelect -Id 'editEnvironmentMedia' -Label 'Setup media' -Variant 'outlined' -DefaultValue $environmentMedia -FullWidth -Option {
                                            New-UDSelectOption -Name 'Copy the media to the node' -Value 'Copy'
                                            New-UDSelectOption -Name 'Read the media from the share with CredSSP' -Value 'CredSsp'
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
                                        New-UDTextbox -Id 'newSiteName' -Label 'Name' -HelperText 'A data center, network, or domain, for example Frankfurt' -FullWidth
                                    } -Footer {
                                        New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                        New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                                            try {
                                                $created = New-SqlWizardAppProfile -EnvironmentProfileId $environmentId -Name ([string](Get-UDElement -Id 'newSiteName').value) -Confirm:$false
                                                Show-UDToast -Message "Added the site profile $($created.Name)."
                                                Hide-UDModal
                                                Sync-UDElement -Id $environmentRefreshId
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

                    Show-SqlWizardAppProfileSettingTable -Kind Environment -ProfileId $environmentId -ProfileName $current.Name -Settings $current.Settings -BaselineSettings $baselineSettings -CanEdit $canEdit -RefreshId $environmentRefreshId

                    foreach ($site in @($current.Sites | Where-Object -FilterScript { $null -ne $_ })) {
                        $siteId = $site.Id
                        $siteName = $site.Name
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '16px'; paddingLeft = '16px'; borderLeft = '3px solid #c5d3e3' } } -Content {
                            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                                New-UDIcon -Icon 'LocationDot' -Style @{ color = '#1f3a5f' }
                                New-UDTypography -Text "Site $siteName" -Variant 'subtitle1'
                                New-UDChip -Label "$($site.DefinitionCount) definition(s)" -Size 'small' -Variant 'outlined'
                                if ($canEdit) {
                                    New-UDButton -Text 'Rename' -Variant 'text' -Size 'small' -OnClick {
                                        Show-UDModal -Header { New-UDTypography -Text "Rename site $siteName" -Variant 'h6' } -Content {
                                            New-UDTextbox -Id 'editSiteName' -Label 'Name' -Value $siteName -FullWidth
                                        } -Footer {
                                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                            New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                                try {
                                                    $saved = Set-SqlWizardAppProfile -Kind Site -Id $siteId -Name ([string](Get-UDElement -Id 'editSiteName').value) -Confirm:$false
                                                    Show-UDToast -Message "Renamed the site profile to $($saved.Name)."
                                                    Hide-UDModal
                                                    Sync-UDElement -Id $environmentRefreshId
                                                }
                                                catch {
                                                    Show-UDToast -Message "The site profile was not renamed: $($_.Exception.Message)" -Duration 10000
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Show-SqlWizardAppProfileSettingTable -Kind Site -ProfileId $siteId -ProfileName "$($current.Name) / $siteName" -Settings $site.Settings -BaselineSettings $baselineSettings -CanEdit $canEdit -RefreshId $environmentRefreshId
                        }
                    }
                }
            }
        }
    }
}

New-UDPage -Name 'Baseline profile' -Url '/baseline-profile' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Baseline profile' -Variant 'h5'
        New-UDTypography -Text 'The baseline holds the defaults of the whole service, for every customer. Environment and site profiles of a customer override it, and an install definition overrides them all. Changes apply to the next version a definition saves; saved versions keep what they were saved with.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'baselineView' -Content {
            $baseline = Get-SqlWizardAppBaselineProfile
            if ($baseline.UpdatedBy) {
                New-UDTypography -Text "Last changed by $($baseline.UpdatedBy) at $($baseline.UpdatedAt) (UTC)." -Variant 'caption' -GutterBottom
            }
            Show-SqlWizardAppProfileSettingTable -Kind Baseline -ProfileName 'the baseline' -Settings $baseline.Settings -CanEdit $true -RefreshId 'baselineView'
        }
    }
}
