# Customer > Profiles, the profile editor, and Administration > Baseline profile (phase 2 plan P16, P29, P30, P33).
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
        New-UDTypography -Text 'Defaults of the wizard in layers. Each customer decides which layers it uses, such as Environment, Application, or Site, and a definition picks at most one profile per layer. The baseline of the service comes first, then the layers in their order, then the definition: a later one wins. Changes apply to the next version a definition saves; saved versions keep what they were saved with.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
        if ($customers.Count -gt 1) {
            # The outlined label sits above the box; the margin keeps it off the text.
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '20px'; maxWidth = '320px' } } -Content {
                New-UDSelect -Id 'profileCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $Session:SqlWizardProfileCustomerId -Option {
                    foreach ($customer in $customers) {
                        New-UDSelectOption -Name $customer.Name -Value $customer.Id
                    }
                } -OnChange {
                    $Session:SqlWizardProfileCustomerId = $EventData
                    Sync-UDElement -Id 'profilesView'
                }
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
        $layers = @(Get-SqlWizardAppProfileLayer -CustomerId $profileCustomerId)

        # The layers and their merge order.
        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDIcon -Icon 'LayerGroup' -Style @{ color = '#1f3a5f' }
                    New-UDTypography -Text "Layers of $profileCustomerName" -Variant 'h6'
                    New-UDChip -Label $(if ($canEdit) { 'You can edit' } else { 'View only' }) -Size 'small' -Variant 'outlined'
                }
                if ($canEdit) {
                    New-UDButton -Text '+ Layer' -Variant 'contained' -OnClick {
                        Show-UDModal -Header { New-UDTypography -Text "New layer for $profileCustomerName" -Variant 'h6' } -Content {
                            New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                New-UDTextbox -Id 'newLayerName' -Label 'Name' -Variant 'outlined' -HelperText 'Letters, digits, and hyphens, for example Environment, Application, or Site' -FullWidth
                                New-UDTypography -Text 'The new layer comes last, so its profiles win over those of the layers before it. You can move it afterwards.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                            }
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                                try {
                                    $created = New-SqlWizardAppProfileLayer -CustomerId $profileCustomerId -Name ([string](Get-UDElement -Id 'newLayerName').value) -Confirm:$false
                                    Show-UDToast -Message "Added the layer $($created.Name)."
                                    Hide-UDModal
                                    Sync-UDElement -Id 'profilesView'
                                }
                                catch {
                                    Show-UDToast -Message "The layer was not added: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            }
            if ($layers.Count -eq 0) {
                New-UDTypography -Text "$profileCustomerName has no layers yet, so the baseline and the wizard answers apply. Add a layer, for example Environment for Dev, Test, and Prod, then add its profiles." -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '8px' }
            }
            foreach ($layer in $layers) {
                $layerId = $layer.Id
                $layerName = $layer.Name
                $isFirst = $layer.Position -eq 1
                $isLast = $layer.Position -eq $layers.Count
                $profileCount = @($layer.Profiles).Count
                New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                    New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                        New-UDChip -Label ([string]$layer.Position) -Size 'small' -Color 'primary'
                        New-UDTypography -Text $layerName -Variant 'subtitle1'
                        New-UDTypography -Text $(if ($profileCount -eq 1) { '1 profile' } else { "$profileCount profiles" }) -Variant 'body2' -Sx @{ color = 'text.secondary' }
                    }
                    if ($canEdit) {
                        New-UDStack -Direction 'row' -Spacing 1 -Children {
                            New-UDButton -Text 'Up' -Icon (New-UDIcon -Icon 'ArrowUp') -Variant 'text' -Size 'small' -Disabled:$isFirst -OnClick {
                                try {
                                    $null = Set-SqlWizardAppProfileLayer -Id $layerId -Move Up -Confirm:$false
                                    Sync-UDElement -Id 'profilesView'
                                }
                                catch {
                                    Show-UDToast -Message "The layer was not moved: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                            New-UDButton -Text 'Down' -Icon (New-UDIcon -Icon 'ArrowDown') -Variant 'text' -Size 'small' -Disabled:$isLast -OnClick {
                                try {
                                    $null = Set-SqlWizardAppProfileLayer -Id $layerId -Move Down -Confirm:$false
                                    Sync-UDElement -Id 'profilesView'
                                }
                                catch {
                                    Show-UDToast -Message "The layer was not moved: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                            New-UDButton -Text 'Rename' -Variant 'text' -Size 'small' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "Rename the layer $layerName" -Variant 'h6' } -Content {
                                    New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                        New-UDTextbox -Id 'editLayerName' -Label 'Name' -Variant 'outlined' -Value $layerName -FullWidth
                                    }
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                        try {
                                            $saved = Set-SqlWizardAppProfileLayer -Id $layerId -Name ([string](Get-UDElement -Id 'editLayerName').value) -Confirm:$false
                                            Show-UDToast -Message "Renamed the layer to $($saved.Name)."
                                            Hide-UDModal
                                            Sync-UDElement -Id 'profilesView'
                                        }
                                        catch {
                                            Show-UDToast -Message "The layer was not renamed: $($_.Exception.Message)" -Duration 10000
                                        }
                                    }
                                }
                            }
                            if ($profileCount -eq 0) {
                                New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -OnClick {
                                    try {
                                        Remove-SqlWizardAppProfileLayer -Id $layerId -Confirm:$false
                                        Show-UDToast -Message "Removed the layer $layerName."
                                        Sync-UDElement -Id 'profilesView'
                                    }
                                    catch {
                                        Show-UDToast -Message "The layer was not removed: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (-not $canEdit) {
                New-UDTypography -Text "Only the role $profileCustomerName-Admin or a PSU Administrator changes these layers and profiles." -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '8px' }
            }
        }

        # One card per layer with its profiles.
        $settingsButtonText = if ($canEdit) { 'Edit settings' } else { 'View settings' }
        foreach ($layer in $layers) {
            $layerId = $layer.Id
            $layerName = $layer.Name
            $layerProfiles = @($layer.Profiles)
            New-UDCard -Content {
                New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                    New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                        New-UDChip -Label ([string]$layer.Position) -Size 'small' -Color 'primary'
                        New-UDTypography -Text $layerName -Variant 'h6'
                    }
                    if ($canEdit) {
                        New-UDButton -Text "+ $layerName" -Variant 'outlined' -Size 'small' -OnClick {
                            Show-UDModal -Header { New-UDTypography -Text "New profile in $layerName" -Variant 'h6' } -Content {
                                New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                    New-UDTextbox -Id 'newProfileName' -Label 'Name' -Variant 'outlined' -HelperText 'Letters, digits, and hyphens, for example Prod or ERP' -FullWidth
                                    New-UDTypography -Text 'You set the settings after adding the profile, in its editor.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                                }
                            } -Footer {
                                New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                New-UDButton -Text 'Add and edit settings' -Variant 'contained' -OnClick {
                                    try {
                                        $created = New-SqlWizardAppProfile -LayerId $layerId -Name ([string](Get-UDElement -Id 'newProfileName').value) -Confirm:$false
                                        Show-UDToast -Message "Added the profile $($created.Name)."
                                        Hide-UDModal
                                        Invoke-UDRedirect -Url "/profile-settings/$($created.Id)"
                                    }
                                    catch {
                                        Show-UDToast -Message "The profile was not added: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
                    }
                }
                if ($layerProfiles.Count -eq 0) {
                    New-UDTypography -Text "No profiles in $layerName yet." -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '8px' }
                }
                foreach ($profileItem in $layerProfiles) {
                    $profileItemId = $profileItem.Id
                    $profileItemName = $profileItem.Name
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '10px'; paddingTop = '8px'; borderTop = '1px solid #eef0f3' } } -Content {
                        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                                New-UDTypography -Text $profileItemName -Variant 'subtitle1'
                                New-UDChip -Label $(if ($profileItem.SettingCount) { "$($profileItem.SettingCount) settings" } else { 'no settings' }) -Size 'small' -Color 'primary' -Variant 'outlined'
                                New-UDChip -Label "$($profileItem.DefinitionCount) definition(s)" -Size 'small' -Variant 'outlined'
                            }
                            New-UDStack -Direction 'row' -Spacing 1 -Children {
                                New-UDButton -Text $settingsButtonText -Variant 'contained' -Size 'small' -OnClick { Invoke-UDRedirect -Url "/profile-settings/$profileItemId" }
                                if ($canEdit) {
                                    New-UDButton -Text 'Rename' -Variant 'outlined' -Size 'small' -OnClick {
                                        Show-UDModal -Header { New-UDTypography -Text "Rename $profileItemName" -Variant 'h6' } -Content {
                                            New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                                New-UDTextbox -Id 'editProfileName' -Label 'Name' -Variant 'outlined' -Value $profileItemName -FullWidth
                                            }
                                        } -Footer {
                                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                            New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                                try {
                                                    $saved = Set-SqlWizardAppProfile -Id $profileItemId -Name ([string](Get-UDElement -Id 'editProfileName').value) -Confirm:$false
                                                    Show-UDToast -Message "Renamed the profile to $($saved.Name)."
                                                    Hide-UDModal
                                                    Sync-UDElement -Id 'profilesView'
                                                }
                                                catch {
                                                    Show-UDToast -Message "The profile was not renamed: $($_.Exception.Message)" -Duration 10000
                                                }
                                            }
                                        }
                                    }
                                    New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -OnClick {
                                        Show-UDModal -Header { New-UDTypography -Text "Remove $profileItemName?" -Variant 'h6' } -Content {
                                            New-UDTypography -Text "The profile $profileItemName and its settings are removed from the layer $layerName. A profile that install definitions use cannot be removed; choose another profile for them first." -Variant 'body2'
                                        } -Footer {
                                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                            New-UDButton -Text 'Remove' -Variant 'contained' -OnClick {
                                                try {
                                                    Remove-SqlWizardAppProfile -Id $profileItemId -Confirm:$false
                                                    Show-UDToast -Message "Removed the profile $profileItemName."
                                                    Hide-UDModal
                                                    Sync-UDElement -Id 'profilesView'
                                                }
                                                catch {
                                                    Show-UDToast -Message "The profile was not removed: $($_.Exception.Message)" -Duration 15000
                                                    Hide-UDModal
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if ($profileItem.SettingSummary) {
                            New-UDTypography -Text $profileItem.SettingSummary -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '4px' }
                        }
                    }
                }
            }
        }

        # Owner teams (phase 2 plan P42, mockup 1 of 2026-12-25); WP15 adds the group of each team's role (P49, mockup 7-1).
        # The table lists the teams the customer added; a team only a step names shows below it with Add (owner, 2026-12-25).
        $allTeamRows = @(Get-SqlWizardAppOwnerTeam -CustomerId $profileCustomerId)
        $teamRows = @($allTeamRows | Where-Object -FilterScript { $_.Added -or $_.Fixed })
        $stepOnlyTeams = @($allTeamRows | Where-Object -FilterScript { -not $_.Added -and -not $_.Fixed })
        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDIcon -Icon 'Users' -Style @{ color = '#1f3a5f' }
                    New-UDTypography -Text 'Owner teams' -Variant 'h6'
                }
                if ($canEdit) {
                    New-UDButton -Text '+ Team' -Variant 'contained' -OnClick {
                        Show-UDModal -Header { New-UDTypography -Text "New owner team for $profileCustomerName" -Variant 'h6' } -Content {
                            New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                New-UDTextbox -Id 'newTeamName' -Label 'Name' -Variant 'outlined' -HelperText 'Letters and digits, as the steps name the team, for example AD or Network' -FullWidth
                                New-UDTextbox -Id 'newTeamGroup' -Label 'Group (optional)' -Variant 'outlined' -HelperText 'Windows group as DOMAIN\Group or SID; its members see the team''s requests. Empty: the requests are only in the package.' -FullWidth
                            }
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                                try {
                                    $createdTeam = New-SqlWizardAppOwnerTeam -CustomerId $profileCustomerId -Name ([string](Get-UDElement -Id 'newTeamName').value) -Confirm:$false
                                    $newTeamGroup = ([string](Get-UDElement -Id 'newTeamGroup').value).Trim()
                                    if ($newTeamGroup) {
                                        try {
                                            $createdTeam = Set-SqlWizardAppOwnerTeamGroup -Id $createdTeam.Id -IdentityGroup $newTeamGroup -Confirm:$false
                                        }
                                        catch {
                                            Show-UDToast -Message "Added the owner team $($createdTeam.Name), but not its group: $($_.Exception.Message)" -Duration 15000
                                            Hide-UDModal
                                            Sync-UDElement -Id 'profilesView'
                                            return
                                        }
                                    }
                                    Show-UDToast -Message "Added the owner team $($createdTeam.Name)."
                                    Hide-UDModal
                                    Sync-UDElement -Id 'profilesView'
                                }
                                catch {
                                    Show-UDToast -Message "The team was not added: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            }
            New-UDTypography -Text 'Teams that own a part of the install the SQL team may not do itself, for example AD objects or IP addresses. A profile sets per team whether the package does it (Execute), only checks it (Verify), or asks the team for it (Handoff). A step whose team is not added here runs as chosen in step 9. The members of a team''s group see its requests under Customer > Requests.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '4px'; marginBottom = '8px' }
            $cellStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; verticalAlign = 'top' }
            $headStyle = @{ padding = '8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; color = '#1f3a5f'; fontWeight = 600; background = '#fafbfc' }
            New-UDElement -Tag 'table' -Attributes @{ style = @{ borderCollapse = 'collapse'; width = '100%'; fontSize = '14px' } } -Content {
                New-UDElement -Tag 'tr' -Content {
                    foreach ($heading in 'Team', 'Group (role)', 'Built-in steps', 'Custom steps', 'Profiles that set a mode', 'Open requests', '') {
                        New-UDElement -Tag 'th' -Attributes @{ style = $headStyle } -Content { $heading }
                    }
                }
                foreach ($teamRow in $teamRows) {
                    $teamId = $teamRow.Id
                    $teamName = $teamRow.Name
                    $teamModes = @($teamRow.ProfileModes)
                    $teamGroup = [string]$teamRow.IdentityGroup
                    $teamOpen = [int]$teamRow.OpenRequests
                    New-UDElement -Tag 'tr' -Content {
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            New-UDElement -Tag 'b' -Content { $teamName }
                            if ($teamRow.Fixed) { New-UDChip -Label 'always there' -Size 'small' -Variant 'outlined' -Style @{ marginLeft = '6px' } }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            if ($teamRow.Fixed) {
                                New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#6b7280' } } -Content { 'The customer''s Reader, Author, and Admin roles' }
                            }
                            elseif ($teamGroup) {
                                New-UDElement -Tag 'div' -Content { $teamGroup }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ fontFamily = 'Consolas, monospace'; fontSize = '12px'; color = '#6b7280' } } -Content { $teamRow.RoleName }
                            }
                            else {
                                New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#6b7280' } } -Content { 'No group: nobody sees its requests in the app' }
                            }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $(if ($teamRow.BuiltInSteps.Count -gt 0) { $teamRow.BuiltInSteps -join ', ' } else { '–' }) }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content { $(if ($teamRow.CustomSteps.Count -gt 0) { $teamRow.CustomSteps -join ', ' } else { '–' }) }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            if ($teamRow.Fixed) {
                                'Always Execute: the team that runs the package'
                            }
                            elseif ($teamModes.Count -eq 0) {
                                'None: its steps run as Execute'
                            }
                            else {
                                @($teamModes | ForEach-Object -Process { "$($_.Origin): $($_.Mode)" }) -join ' · '
                            }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            if ($teamOpen -gt 0) {
                                New-UDChip -Label "$teamOpen open" -Size 'small' -Style @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
                            }
                            else {
                                '–'
                            }
                        }
                        New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle } -Content {
                            if ($canEdit -and $teamRow.Added -and -not $teamRow.Fixed) {
                                New-UDButton -Text 'Edit' -Variant 'text' -Size 'small' -OnClick {
                                    Show-UDModal -Header { New-UDTypography -Text "Edit the owner team $teamName" -Variant 'h6' } -Content {
                                        New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                            New-UDTextbox -Id 'editTeamName' -Label 'Name' -Variant 'outlined' -Value $teamName -HelperText 'The modes the profiles set and the team''s role move to the new name. Steps name their team in their manifest, so the new name should match them.' -FullWidth
                                            New-UDTextbox -Id 'editTeamGroup' -Label 'Group' -Variant 'outlined' -Value $teamGroup -HelperText 'Windows group as DOMAIN\Group or SID, as for the customer roles; its members see the team''s requests. Empty removes the role. Named users and Entra ID groups follow later.' -FullWidth
                                        }
                                    } -Footer {
                                        New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                        New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                            $newName = ([string](Get-UDElement -Id 'editTeamName').value).Trim()
                                            $newGroup = ([string](Get-UDElement -Id 'editTeamGroup').value).Trim()
                                            try {
                                                if ($newName -cne $teamName) {
                                                    $null = Rename-SqlWizardAppOwnerTeam -Id $teamId -Name $newName -Confirm:$false
                                                }
                                                if ($newGroup -ne $teamGroup) {
                                                    $null = Set-SqlWizardAppOwnerTeamGroup -Id $teamId -IdentityGroup $newGroup -Confirm:$false
                                                }
                                                Show-UDToast -Message "Saved the owner team $newName."
                                                Hide-UDModal
                                                Sync-UDElement -Id 'profilesView'
                                            }
                                            catch {
                                                Show-UDToast -Message "The team was not saved: $($_.Exception.Message)" -Duration 10000
                                                Sync-UDElement -Id 'profilesView'
                                            }
                                        }
                                    }
                                }
                                New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -Disabled:($teamOpen -gt 0) -Style @{ color = $(if ($teamOpen -gt 0) { '#b8bec7' } else { '#b91c1c' }) } -OnClick {
                                    try {
                                        Remove-SqlWizardAppOwnerTeam -Id $teamId -Confirm:$false
                                        Show-UDToast -Message "Removed the owner team $teamName."
                                        Sync-UDElement -Id 'profilesView'
                                    }
                                    catch {
                                        Show-UDToast -Message "The team was not removed: $($_.Exception.Message)" -Duration 15000
                                    }
                                }
                            }
                        }
                    }
                }
            }
            foreach ($stepOnlyTeam in $stepOnlyTeams) {
                $stepOnlyName = $stepOnlyTeam.Name
                $stepOnlySteps = @($stepOnlyTeam.BuiltInSteps) + @($stepOnlyTeam.CustomSteps)
                New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '8px'; marginTop = '10px'; padding = '8px 12px'; background = '#f8fafc'; border = '1px dashed #cbd5e1'; borderRadius = '6px'; fontSize = '13px'; color = '#475569' } } -Content {
                    New-UDElement -Tag 'span' -Attributes @{ style = @{ flex = '1' } } -Content {
                        "The steps $($stepOnlySteps -join ', ') name the team $stepOnlyName. Without that team the SQL team runs them in Execute; add it to hand them over or have them checked in a profile."
                    }
                    if ($canEdit) {
                        # Same dialog as + Team, with the name the steps use (owner, 2026-12-25).
                        New-UDButton -Text "Add $stepOnlyName" -Variant 'text' -Size 'small' -OnClick {
                            Show-UDModal -Header { New-UDTypography -Text "New owner team for $profileCustomerName" -Variant 'h6' } -Content {
                                New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                                    New-UDTextbox -Id 'newTeamName' -Label 'Name' -Variant 'outlined' -Value $stepOnlyName -Disabled -HelperText 'The name the steps use for the team' -FullWidth
                                    New-UDTextbox -Id 'newTeamGroup' -Label 'Group (optional)' -Variant 'outlined' -HelperText 'Windows group as DOMAIN\Group or SID; its members see the team''s requests. Empty: the requests are only in the package.' -FullWidth
                                }
                            } -Footer {
                                New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                                    try {
                                        $createdTeam = New-SqlWizardAppOwnerTeam -CustomerId $profileCustomerId -Name $stepOnlyName -Confirm:$false
                                        $newTeamGroup = ([string](Get-UDElement -Id 'newTeamGroup').value).Trim()
                                        if ($newTeamGroup) {
                                            try {
                                                $createdTeam = Set-SqlWizardAppOwnerTeamGroup -Id $createdTeam.Id -IdentityGroup $newTeamGroup -Confirm:$false
                                            }
                                            catch {
                                                Show-UDToast -Message "Added the owner team $($createdTeam.Name), but not its group: $($_.Exception.Message)" -Duration 15000
                                                Hide-UDModal
                                                Sync-UDElement -Id 'profilesView'
                                                return
                                            }
                                        }
                                        Show-UDToast -Message "Added the owner team $($createdTeam.Name)."
                                        Hide-UDModal
                                        Sync-UDElement -Id 'profilesView'
                                    }
                                    catch {
                                        Show-UDToast -Message "The team was not added: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

# One page per profile: the editor with a card per wizard step (plan P16). The navigation does not list it.
New-UDPage -Name 'Profile settings' -Url '/profile-settings/:profileId' -Content {
    try {
        $editor = Get-SqlWizardAppProfileEditor -Kind Profile -Id $profileId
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
