New-UDPage -Name 'Wizard' -Url '/wizard/:definitionId' -Content {
    # Layout, sections, and texts follow the spec mockups in docs/spec/images (wizard-01 to wizard-08).
    # Steps of phase 1; 7 (phase 3) and 9 (phase 2) show greyed out and keep their numbers. Ready marks the steps built so far.
    $wizardSteps = @(
        @{ Number = 1; Label = 'Topology'; Ready = $true }
        @{ Number = 2; Label = 'Media'; Ready = $true }
        @{ Number = 3; Label = 'Features'; Ready = $true }
        @{ Number = 4; Label = 'Accounts'; Ready = $true }
        @{ Number = 5; Label = 'Storage'; Ready = $true }
        @{ Number = 6; Label = 'Network'; Ready = $true }
        @{ Number = 7; Label = 'HA'; Ready = $false }
        @{ Number = 8; Label = 'Configuration'; Ready = $true }
        @{ Number = 9; Label = 'Custom steps'; Ready = $true }
        @{ Number = 10; Label = 'Review'; Ready = $true }
        @{ Number = 11; Label = 'Generate'; Ready = $true }
    )
    $lastReadyStep = 11

    try {
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId
    }
    catch {
        New-UDAlert -Severity 'error' -Text "The install definition cannot be opened: $($_.Exception.Message)"
        return
    }

    if (-not $Session:SqlWizardStep) {
        $Session:SqlWizardStep = @{}
    }
    if (-not $Session:SqlWizardErrors) {
        $Session:SqlWizardErrors = @{}
    }
    $Session:SqlWizardStep[$DefinitionId] = [Math]::Min($state.CurrentStep, $lastReadyStep)
    # Open step 10 on the start page's requests card (WP15) opens the review once.
    if ($Session:SqlWizardOpenStep -and $Session:SqlWizardOpenStep.ContainsKey($DefinitionId)) {
        $Session:SqlWizardStep[$DefinitionId] = [int]$Session:SqlWizardOpenStep[$DefinitionId]
        $Session:SqlWizardOpenStep.Remove($DefinitionId)
    }
    $Session:SqlWizardErrors[$DefinitionId] = @()

    New-UDDynamic -Id 'wizardBody' -Content {
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId
        $isAuthor = $state.Permission -eq 'Author'
        $current = $Session:SqlWizardStep[$DefinitionId]
        # Steps 10 and 11 have no input of their own; only the steps before them save the form.
        $savesInput = $isAuthor -and $current -le 9
        $nodes = @($state.Nodes)
        $nodeCount = [Math]::Max(1, $nodes.Count)
        # Step 1 offers one profile choice per layer of the customer (phase 2 plan P33).
        $profileLayerIds = [string[]]@($state.ProfileLayers | ForEach-Object -Process { $_.Id })
        # Step 9 lists the built-in steps and the custom steps of the customer in run order (phase 2 plan P38). A ticked step
        # shows its mode and parameters; a ticked step that cannot run now keeps its stored values until it is unticked.
        $stepChoices = @(if ($current -eq 9) { Get-SqlWizardAppStepChoice -DefinitionId $DefinitionId })
        $customStepFields = @(foreach ($stepChoice in @($stepChoices | Where-Object -FilterScript { -not $_.BuiltIn -and ($_.Selected -or ($_.Applicable -and $_.Choosable)) })) {
                [pscustomobject]@{
                    Name       = $stepChoice.Key
                    Id         = $stepChoice.Id
                    Selected   = $stepChoice.Selected -and $stepChoice.Applicable -and $stepChoice.Choosable
                    Parameters = @(foreach ($parameterDefinition in @($stepChoice.Parameters | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                            [pscustomobject]@{ Name = [string]$parameterDefinition['Name']; Type = [string]$parameterDefinition['Type'] }
                        })
                    Mode       = $stepChoice.Mode
                    Values     = $stepChoice.Values
                }
            })
        # While errors are shown, leaving a text field saves the step and checks it again, so fixed fields drop out of the list without Next.
        $recheckOnBlur = {
            if ($savesInput -and @($Session:SqlWizardErrors[$DefinitionId]).Count -gt 0) {
                $recheck = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -CurrentStep $current -Confirm:$false
                $Session:SqlWizardErrors[$DefinitionId] = @($recheck.Errors)
                Sync-UDElement -Id 'wizardErrors'
            }
        }
        # What a chosen profile sets wins over the definition: the fields show the profile's value read-only (decision 2026-12-20).
        $answers = $state.AppliedAnswers
        $profileSet = @{}
        foreach ($profileAnswer in @($state.ProfileAnswers)) {
            $profileSet[$profileAnswer.Name] = $profileAnswer
        }
        # Rules of the baseline and the chosen profiles (plan P34): a lock shows as the lock tag, because a locked value is applied;
        # the other rules show as a hint next to the field, and forbidden choices are greyed out. The rule on the memory left for
        # Windows shows at max server memory, which decides it.
        $ruleHints = @{}
        $forbiddenBy = @{}
        $lockRules = @{}
        $ruleSources = @(
            foreach ($rule in @($state.Layers.BaselinePolicies | Where-Object -FilterScript { $null -ne $_ })) { @{ Rule = $rule; Origin = 'Baseline' } }
            foreach ($chosenProfile in @($state.Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
                foreach ($rule in @($chosenProfile.Policies | Where-Object -FilterScript { $null -ne $_ })) { @{ Rule = $rule; Origin = $chosenProfile.Origin } }
            }
        )
        foreach ($ruleSource in $ruleSources) {
            $rule = $ruleSource.Rule
            $ruleSetting = [string]$rule['setting']
            if ([string]$rule['type'] -eq 'Lock') {
                if (-not $lockRules.ContainsKey($ruleSetting)) { $lockRules[$ruleSetting] = [System.Collections.Generic.List[object]]::new() }
                $lockRules[$ruleSetting].Add(@{ Origin = $ruleSource.Origin; Reason = [string]$rule['reason'] })
            }
            $hintText = switch ([string]$rule['type']) {
                'Range' {
                    $bounds = if ($null -ne $rule['min'] -and $null -ne $rule['max']) { "$($rule['min']) to $($rule['max'])" } elseif ($null -ne $rule['min']) { "at least $($rule['min'])" } else { "at most $($rule['max'])" }
                    if ($ruleSetting -eq 'memoryLeftMB') { "$bounds MB left for Windows" } else { $bounds }
                }
                'Required' { 'required' }
                'Forbidden' {
                    if (-not $forbiddenBy.ContainsKey($ruleSetting)) { $forbiddenBy[$ruleSetting] = @{} }
                    foreach ($forbiddenValue in @($rule['values'])) { $forbiddenBy[$ruleSetting][[string]$forbiddenValue] = $ruleSource.Origin }
                    "not $(@($rule['values']) -join ', ')"
                }
            }
            if ($hintText) {
                $hintSetting = if ($ruleSetting -eq 'memoryLeftMB') { 'maxMemoryMB' } else { $ruleSetting }
                if (-not $ruleHints.ContainsKey($hintSetting)) { $ruleHints[$hintSetting] = [System.Collections.Generic.List[object]]::new() }
                $ruleHints[$hintSetting].Add(@{ Text = $hintText; Origin = $ruleSource.Origin; Reason = [string]$rule['reason'] })
            }
        }
        $isForbidden = {
            param ([string]$Setting, [string]$Value)
            $forbiddenBy.ContainsKey($Setting) -and $forbiddenBy[$Setting].ContainsKey($Value)
        }
        $showValue = {
            param ($Value)
            if ($Value -is [bool]) { if ($Value) { 'Yes' } else { 'No' } }
            elseif ($Value -is [System.Collections.IDictionary]) { @($Value['type'], $Value['name'] | Where-Object -FilterScript { $_ }) -join ' ' }
            elseif ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) { $items = @($Value | Where-Object -FilterScript { $null -ne $_ }); if ($items.Count) { $items -join ', ' } else { '(none)' } }
            elseif ($null -eq $Value -or "$Value" -eq '') { '(empty)' }
            else { [string]$Value }
        }
        $instanceName = if ($null -ne $answers['instanceName']) { [string]$answers['instanceName'] } else { 'MSSQLSERVER' }

        # Columns of the volume table of step 5: the drives of the paths and of the volumes entered so far.
        $pathLetters = foreach ($pathField in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
            if ([string]$answers[$pathField] -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
        }
        $nodeLetters = @($nodes | ForEach-Object -Process { $_['Volumes'] } | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_['Letter']).ToUpperInvariant() })
        $volumeLetters = @(@($pathLetters) + $nodeLetters | Where-Object -FilterScript { $_ -match '^[A-Z]$' } | Sort-Object -Unique)

        # Layout helpers; they run while the page renders, so loop variables keep their current values.
        # A field a chosen profile sets carries a lock and the profile's name next to it (look A, chosen 2026-12-20).
        # A layer that also locks the setting reads "Locked by <layer>", with the reason of the lock beside the tag (plan P34).
        $lockTag = {
            param ([string[]]$Origin, [string[]]$Setting)
            $locks = @($Setting | Where-Object -FilterScript { $_ -and $lockRules.ContainsKey($_) } | ForEach-Object -Process { $lockRules[$_] } | Where-Object -FilterScript { $_.Origin -in $Origin })
            New-UDElement -Tag 'span' -Attributes @{ style = @{ display = 'inline-flex'; flexWrap = 'wrap'; gap = '6px'; alignItems = 'center' } } -Content {
                foreach ($tagOrigin in $Origin) {
                    $lockedHere = @($locks | Where-Object -FilterScript { $_.Origin -eq $tagOrigin }).Count -gt 0
                    if ($lockedHere) { $tagOrigin = "Locked by $tagOrigin" }
                    New-UDElement -Tag 'span' -Attributes @{ title = 'Set by this layer; change it on the Profiles page or, for the baseline, on the Baseline profile page.'; style = @{ display = 'inline-flex'; alignItems = 'center'; gap = '5px'; backgroundColor = '#e8eef6'; color = '#1f3a5f'; borderRadius = '10px'; padding = '2px 9px'; fontSize = '12px'; whiteSpace = 'nowrap' } } -Content {
                        New-UDIcon -Icon 'Lock' -Size 'xs'
                        $tagOrigin
                    }
                }
                foreach ($lockReason in @($locks | Where-Object -FilterScript { $_.Reason } | ForEach-Object -Process { $_.Reason } | Select-Object -Unique)) {
                    New-UDTypography -Text $lockReason -Variant 'caption' -Sx @{ color = 'text.secondary' }
                }
            }
        }
        $ruleChip = {
            param ([string[]]$Setting)
            foreach ($hint in @($Setting | Where-Object -FilterScript { $_ -and $ruleHints.ContainsKey($_) } | ForEach-Object -Process { $ruleHints[$_] })) {
                New-UDElement -Tag 'span' -Attributes @{ title = $(if ($hint.Reason) { $hint.Reason } else { 'A rule of this layer; step 10 blocks a value that breaks it.' }); style = @{ display = 'inline-flex'; alignItems = 'center'; gap = '5px'; backgroundColor = '#fef3c7'; color = '#92400e'; borderRadius = '10px'; padding = '2px 9px'; fontSize = '12px'; whiteSpace = 'nowrap'; marginLeft = '6px' } } -Content {
                    "Rule: $($hint.Text) ($($hint.Origin))"
                }
            }
        }
        $lockedBy = {
            param ([string[]]$Setting)
            @($Setting | Where-Object -FilterScript { $_ -and $profileSet.Contains($_) } | ForEach-Object -Process { $profileSet[$_].Origin } | Select-Object -Unique)
        }
        $fieldRow = {
            param ([string]$Label, [scriptblock]$Control, [string]$Note, [string[]]$Setting)
            $lockedOrigins = & $lockedBy $Setting
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '16px'; marginBottom = '12px' } } -Content {
                New-UDTypography -Text $Label -Variant 'body2' -Style @{ width = '200px'; flexShrink = '0'; fontWeight = '600' }
                New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '340px'; flexShrink = '0' } } -Content $Control
                if ($lockedOrigins.Count -gt 0) {
                    & $lockTag $lockedOrigins $Setting
                }
                else {
                    New-UDElement -Tag 'span' -Attributes @{ style = @{ display = 'inline-flex'; flexWrap = 'wrap'; alignItems = 'center'; gap = '4px' } } -Content {
                        if ($Note) {
                            New-UDTypography -Text $Note -Variant 'caption' -Sx @{ color = 'text.secondary' }
                        }
                        & $ruleChip $Setting
                    }
                }
            }
        }
        $sectionTitle = {
            param ([string]$Text)
            New-UDTypography -Text $Text -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginTop = '16px'; marginBottom = '8px' }
        }
        # Check boxes and radio buttons in the same label and control columns as the fields, one per line. PSU draws them a few
        # pixels left of its container (the negative label margin of Material UI); the padding lines it up with the fields.
        $optionRow = {
            param ([string]$Label, [scriptblock]$Boxes, [string]$Note, [string[]]$Setting)
            $lockedOrigins = & $lockedBy $Setting
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'flex-start'; gap = '16px'; marginBottom = '12px' } } -Content {
                New-UDTypography -Text $Label -Variant 'body2' -Style @{ width = '200px'; flexShrink = '0'; fontWeight = '600'; paddingTop = '9px' }
                New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexDirection = 'column'; alignItems = 'flex-start'; paddingLeft = '5px' } } -Content $Boxes
                if ($lockedOrigins.Count -gt 0) {
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ paddingTop = '9px' } } -Content { & $lockTag $lockedOrigins $Setting }
                }
                else {
                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexWrap = 'wrap'; alignItems = 'center'; gap = '4px'; paddingTop = '9px' } } -Content {
                        if ($Note) {
                            New-UDTypography -Text $Note -Variant 'caption' -Sx @{ color = 'text.secondary' }
                        }
                        & $ruleChip $Setting
                    }
                }
            }
        }
        $tableStyle = @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px'; marginBottom = '8px' } }
        $headStyle = @{ style = @{ backgroundColor = '#eef1f5'; textAlign = 'left'; padding = '6px 8px'; fontWeight = '600' } }
        $cellStyle = @{ style = @{ padding = '4px 8px'; borderBottom = '1px solid #e5e7eb'; verticalAlign = 'middle' } }
        $infoBox = {
            param ([string]$Text, [string]$Color = '#eff6ff')
            New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = $Color; borderRadius = '4px'; padding = '10px 14px'; margin = '12px 0'; fontSize = '13px' } } -Content { $Text }
        }

        # Header: definition and step bar (spec image wizard-01: numbered circles with the step name below)
        New-UDCard -Content {
            $versionText = if ($state.Definition.LatestVersion -gt 0) { "v$($state.Definition.LatestVersion)" } else { 'v1' }
            New-UDTypography -Text "Definition: $($state.Definition.Name)  |  $versionText draft  |  Topology: $($state.Topology)  |  Customer $($state.Definition.CustomerName)" -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '16px' }
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; justifyContent = 'space-between'; alignItems = 'flex-start' } } -Content {
                foreach ($wizardStep in $wizardSteps) {
                    $target = $wizardStep.Number
                    $isCurrent = $target -eq $current
                    $circleColor = if ($isCurrent) { '#1f6feb' } elseif ($wizardStep.Ready) { '#c3cad5' } else { '#e5e7eb' }
                    $labelColor = if ($isCurrent) { '#1f6feb' } elseif ($wizardStep.Ready) { '#1f2937' } else { '#9ca3af' }
                    $stepContent = {
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexDirection = 'column'; alignItems = 'center'; minWidth = '80px' } } -Content {
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '28px'; height = '28px'; borderRadius = '50%'; backgroundColor = $circleColor; color = '#ffffff'; display = 'flex'; alignItems = 'center'; justifyContent = 'center'; fontSize = '13px'; fontWeight = '700' } } -Content { [string]$target }
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '6px'; fontSize = '13px'; color = $labelColor; fontWeight = $(if ($isCurrent) { '600' } else { '400' }) } } -Content { $wizardStep.Label }
                        }
                    }
                    if ($wizardStep.Ready -and -not $isCurrent) {
                        New-UDLink -Underline 'none' -Children $stepContent -OnClick {
                            if ($savesInput) {
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -CurrentStep $target -Confirm:$false
                            }
                            $Session:SqlWizardStep[$DefinitionId] = $target
                            $Session:SqlWizardErrors[$DefinitionId] = @()
                            Sync-UDElement -Id 'wizardBody'
                        }
                    }
                    else {
                        & $stepContent
                    }
                }
            }
            if (-not $isAuthor) {
                New-UDAlert -Severity 'info' -Text 'You can view this definition. Only an Author of the customer can change it.'
            }
        }

        # Steps 1 and 5 show an information panel on the right (spec images); the other steps use the full width.
        $hasSidePanel = $current -in 1, 5
        New-UDGrid -Container -Spacing 2 -Children {
            # Left: the form of the step
            New-UDGrid -Item -ExtraSmallSize 12 -MediumSize $(if ($hasSidePanel) { 8 } else { 12 }) -Children {
                New-UDCard -Content {
                    New-UDDynamic -Id 'wizardErrors' -Content {
                        $shownErrors = @($Session:SqlWizardErrors[$DefinitionId])
                        if ($shownErrors.Count -gt 0) {
                            New-UDAlert -Severity 'warning' -Title 'Please check these fields' -Children {
                                foreach ($validationError in $shownErrors) {
                                    New-UDTypography -Text "$($validationError.Field): $($validationError.Message)" -Variant 'body2'
                                }
                            }
                        }
                    }

                    $stepProfileAnswers = @($state.ProfileAnswers | Where-Object -FilterScript { $_.Step -eq $current })
                    if ($current -le 8 -and $stepProfileAnswers.Count -gt 0) {
                        $valueText = if ($stepProfileAnswers.Count -eq 1) { '1 value of this step comes from' } else { "$($stepProfileAnswers.Count) values of this step come from" }
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; flexWrap = 'wrap'; gap = '8px'; backgroundColor = '#f5f8fc'; border = '1px solid #d7e0ec'; borderRadius = '6px'; padding = '7px 12px'; marginBottom = '12px'; fontSize = '13px'; color = '#1f3a5f' } } -Content {
                            New-UDElement -Tag 'span' -Content { $valueText }
                            & $lockTag @($stepProfileAnswers.Origin | Select-Object -Unique)
                            New-UDElement -Tag 'span' -Content { 'and cannot be changed here.' }
                        }
                    }
                    switch ($current) {
                        1 {
                            New-UDTypography -Text '1  Topology and nodes' -Variant 'h6' -GutterBottom
                            & $optionRow 'Topology' {
                                New-UDRadioGroup -Id 'wizard-topology' -Value $(if ($state.Topology) { $state.Topology } else { 'Standalone' }) -Disabled:(-not $isAuthor) -Sx @{ flexDirection = 'row' } -Children {
                                    New-UDRadio -Label 'Standalone (one server)' -Value 'Standalone'
                                    New-UDRadio -Label 'FCI (phase 3)' -Value 'FCI' -Disabled
                                    New-UDRadio -Label 'Availability group (phase 3)' -Value 'AG' -Disabled
                                    New-UDRadio -Label 'AG on FCI (phase 3)' -Value 'AGOnFCI' -Disabled
                                }
                            }
                            & $fieldRow 'Definition name' { New-UDTypography -Text $state.Definition.Name -Variant 'body2' }
                            if ($profileLayerIds.Count -eq 0) {
                                & $fieldRow 'Profiles' { New-UDTypography -Text 'none' -Variant 'body2' } 'The customer has no profile layers yet; the baseline applies.'
                            }
                            for ($layerIndex = 0; $layerIndex -lt $profileLayerIds.Count; $layerIndex++) {
                                $profileLayer = @($state.ProfileLayers)[$layerIndex]
                                $chosenProfile = @($state.Layers.Profiles | Where-Object -FilterScript { $_.LayerId -eq $profileLayer.Id }) | Select-Object -First 1
                                $chosenValue = if ($chosenProfile) { $chosenProfile.ProfileId } else { '(none)' }
                                $layerNote = if ($layerIndex -eq 0) { 'Settings of a chosen profile apply over the baseline; a later layer wins over an earlier one.' }
                                & $fieldRow $profileLayer.Name {
                                    New-UDSelect -Id "wizard-profile-$($profileLayer.Id)" -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Variant 'outlined' -FullWidth -Disabled:(-not $isAuthor) -DefaultValue $chosenValue -Option {
                                        New-UDSelectOption -Name '(none)' -Value '(none)'
                                        foreach ($layerProfile in @($profileLayer.Profiles)) {
                                            New-UDSelectOption -Name $layerProfile.Name -Value $layerProfile.Id
                                        }
                                    } -OnChange {
                                        # The side panel shows the chosen profiles, so the choice is saved at once.
                                        $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount -ProfileLayerId $profileLayerIds
                                        $profileChoice = @($stepInput['profiles'])
                                        $profileChoice[$layerIndex] = $EventData
                                        $stepInput['profiles'] = $profileChoice
                                        $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $stepInput -CurrentStep 1 -Confirm:$false
                                        Sync-UDElement -Id 'wizardBody'
                                    }
                                } $layerNote
                            }
                            # An own value that only repeats the profile value changes nothing, so it is not listed (owner, 2026-12-20).
                            $overriddenAnswers = @($state.ProfileAnswers | Where-Object -FilterScript { $_.Overridden -and -not $_.SameValue })
                            if ($overriddenAnswers.Count -gt 0) {
                                $overrideTitle = if ($overriddenAnswers.Count -eq 1) { '1 own value has no effect' } else { "$($overriddenAnswers.Count) own values have no effect" }
                                New-UDAlert -Severity 'warning' -Title $overrideTitle -Children {
                                    foreach ($overriddenAnswer in $overriddenAnswers) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; flexWrap = 'wrap'; gap = '8px'; margin = '4px 0'; fontSize = '14px' } } -Content {
                                            New-UDElement -Tag 'span' -Content { $overriddenAnswer.Label }
                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#9ca3af'; textDecoration = 'line-through' } } -Content { & $showValue $overriddenAnswer.DefinitionValue }
                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#6b7280' } } -Content { [string][char]0x2192 }
                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ fontWeight = '600' } } -Content { & $showValue $overriddenAnswer.Value }
                                            & $lockTag @($overriddenAnswer.Origin) @($overriddenAnswer.Name)
                                        }
                                    }
                                    New-UDTypography -Text 'The chosen profiles override them. They would come back if the profile were no longer chosen.' -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                    if ($isAuthor) {
                                        New-UDButton -Text 'Use the profile values' -Variant 'outlined' -Size 'small' -Style @{ marginTop = '8px' } -OnClick {
                                            try {
                                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value (Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount -ProfileLayerId $profileLayerIds) -CurrentStep 1 -Confirm:$false
                                                $removedAnswers = @(Remove-SqlWizardAppProfileOverride -DefinitionId $DefinitionId -Confirm:$false)
                                                Show-UDToast -Message "Removed the own values of $($removedAnswers -join ', '); the profile values apply."
                                                Sync-UDElement -Id 'wizardBody'
                                            }
                                            catch {
                                                Show-UDToast -Message "The own values were not removed: $($_.Exception.Message)" -Duration 10000
                                            }
                                        }
                                    }
                                }
                            }
                            & $fieldRow 'Domain' { New-UDTextbox -Id 'wizard-domain' -OnBlur $recheckOnBlur -Value $answers['domain'] -Placeholder 'contoso.com' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('domain')) } 'DNS domain of the nodes' -Setting 'domain'

                            & $sectionTitle 'Nodes'
                            $largeMemoryNodes = @($nodes | Where-Object -FilterScript { ($_['MemoryGB'] -is [int] -or $_['MemoryGB'] -is [long]) -and $_['MemoryGB'] -ge 1024 })
                            if ($largeMemoryNodes) {
                                New-UDAlert -Severity 'warning' -Text "Memory is entered in GB: $(@($largeMemoryNodes | ForEach-Object -Process { "$($_['ComputerName']) has $($_['MemoryGB']) GB" }) -join ', '). If you meant MB, enter for example 4096 MB or 4."
                            }
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'Computer name', 'Memory (GB)', 'Logical cores', 'WinRM and operating system', '') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    for ($index = 0; $index -lt $nodeCount; $index++) {
                                        $node = if ($index -lt $nodes.Count) { $nodes[$index] } else { @{} }
                                        $nodeIndex = $index
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-computerName" -OnBlur $recheckOnBlur -Value $node['ComputerName'] -Placeholder 'SQL01' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-memoryGB" -OnBlur $recheckOnBlur -Value $(if ($null -ne $node['MemoryGB']) { [string]$node['MemoryGB'] }) -Placeholder '32 or 4096 MB' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-logicalCores" -OnBlur $recheckOnBlur -Value $(if ($null -ne $node['LogicalCores']) { [string]$node['LogicalCores'] }) -Placeholder '8' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDElement -Tag 'span' -Id "wizard-node-$nodeIndex-status" -Content { 'Not tested' } }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                if ($isAuthor) {
                                                    New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                                        $computerName = (Get-UDElement -Id "wizard-node-$nodeIndex-computerName").value
                                                        $domain = (Get-UDElement -Id 'wizard-domain').value
                                                        try {
                                                            $facts = Get-SqlWizardAppNodeFact -ComputerName $computerName -Domain $domain
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-memoryGB" -Properties @{ value = [string]$facts.MemoryGB }
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-logicalCores" -Properties @{ value = [string]$facts.LogicalCores }
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-status" -Content { "Reachable - $($facts.OperatingSystem)" }
                                                            # Keep the facts at once and check the step again while errors are shown; the fields may not hold the new values yet, so they are set here.
                                                            $lookupInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount -ProfileLayerId $profileLayerIds
                                                            $lookupInput['nodes'][$nodeIndex]['ComputerName'] = $computerName
                                                            $lookupInput['nodes'][$nodeIndex]['MemoryGB'] = [string]$facts.MemoryGB
                                                            $lookupInput['nodes'][$nodeIndex]['LogicalCores'] = [string]$facts.LogicalCores
                                                            $lookupResult = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $lookupInput -CurrentStep 1 -Confirm:$false
                                                            if (@($Session:SqlWizardErrors[$DefinitionId]).Count -gt 0) {
                                                                $Session:SqlWizardErrors[$DefinitionId] = @($lookupResult.Errors)
                                                                Sync-UDElement -Id 'wizardErrors'
                                                            }
                                                            Show-UDToast -Message "Read and saved the facts of $computerName."
                                                        }
                                                        catch {
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-status" -Content { 'Not reachable' }
                                                            Show-UDToast -Message $_.Exception.Message -Duration 10000
                                                        }
                                                    }
                                                    if ($nodeCount -gt 1) {
                                                        New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                                                            $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount -ProfileLayerId $profileLayerIds
                                                            $stepInput['nodes'] = @(for ($other = 0; $other -lt $nodeCount; $other++) { if ($other -ne $nodeIndex) { $stepInput['nodes'][$other] } })
                                                            $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $stepInput -CurrentStep 1 -Confirm:$false
                                                            Sync-UDElement -Id 'wizardBody'
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            if ($isAuthor) {
                                New-UDButton -Text '+ Add node' -Variant 'text' -OnClick {
                                    $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount -ProfileLayerId $profileLayerIds
                                    $stepInput['nodes'] = @($stepInput['nodes']) + @(@{})
                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $stepInput -CurrentStep 1 -Confirm:$false
                                    Sync-UDElement -Id 'wizardBody'
                                }
                            }
                        }
                        2 {
                            New-UDTypography -Text '2  Version and media' -Variant 'h6' -GutterBottom
                            $versions = @(Get-SqlWizardAppSqlVersion | Sort-Object -Property Version -Descending)
                            & $optionRow 'SQL Server version' {
                                New-UDRadioGroup -Id 'wizard-sqlVersion' -Value $state.SqlVersion -Disabled:(-not $isAuthor) -Children {
                                    foreach ($version in $versions) {
                                        $status = if ($version.EndOfSupportWarning) { 'extended support ends within 12 months' } else { 'supported' }
                                        New-UDRadio -Label "$($version.Name)  -  extended support until $($version.ExtendedEnd.ToString('yyyy-MM-dd')), $status" -Value $version.Version
                                    }
                                }
                            }
                            & $infoBox 'SQL Server 2016 and older are hidden: they are out of extended support.' '#f9fafb'
                            if ($state.SqlVersion -and $state.SqlVersion -notin $versions.Version) {
                                & $infoBox "SQL Server $($state.SqlVersion) is no longer offered. Choose another version." '#fff7e6'
                            }
                            & $sectionTitle 'Edition and media'
                            & $fieldRow 'Edition' {
                                New-UDSelect -Id 'wizard-edition' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Variant 'outlined' -DefaultValue $answers['edition'] -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('edition')) -Option {
                                    foreach ($edition in 'Developer', 'Express', 'Evaluation', 'Standard', 'Enterprise') {
                                        New-UDSelectOption -Name $(if (& $isForbidden 'edition' $edition) { "$edition (forbidden by $($forbiddenBy['edition'][$edition]))" } else { $edition }) -Value $edition -Disabled:(& $isForbidden 'edition' $edition)
                                    }
                                }
                            } -Setting 'edition'
                            & $fieldRow 'Setup media' { New-UDTextbox -Id 'wizard-mediaPath' -OnBlur $recheckOnBlur -Value $answers['mediaPath'] -Placeholder '\\fileserver\media\SQL2022' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('mediaPath')) } 'UNC path of the extracted setup media' -Setting 'mediaPath'
                            & $fieldRow 'Cumulative update' { New-UDTextbox -Id 'wizard-updatePath' -OnBlur $recheckOnBlur -Value $answers['updatePath'] -Placeholder '\\fileserver\media\SQL2022-CU' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('updatePath')) } 'Optional; UNC path of the update folder' -Setting 'updatePath'
                            & $fieldRow 'Product key' { New-UDTextbox -Id 'wizard-productKeySecret' -OnBlur $recheckOnBlur -Value $answers['productKeySecret'] -Placeholder 'sql2022-ent-pid' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('productKeySecret')) } 'Optional; name of the secret on the run host' -Setting 'productKeySecret'
                        }
                        3 {
                            New-UDTypography -Text '3  Features and instance' -Variant 'h6' -GutterBottom
                            $features = @($answers['features'])
                            & $optionRow 'Features' {
                                New-UDCheckBox -Id 'wizard-feature-Engine' -Label 'Database Engine (required)' -Checked $true -Disabled
                                New-UDCheckBox -Id 'wizard-feature-Replication' -Label 'Replication' -Checked ('Replication' -in $features) -Disabled:(-not $isAuthor -or $profileSet.Contains('features') -or ('Replication' -notin $features -and (& $isForbidden 'features' 'Replication')))
                                New-UDCheckBox -Id 'wizard-feature-FullText' -Label 'Full-Text Search' -Checked ('FullText' -in $features) -Disabled:(-not $isAuthor -or $profileSet.Contains('features') -or ('FullText' -notin $features -and (& $isForbidden 'features' 'FullText')))
                            } -Setting 'features'

                            $isDefault = $instanceName -eq 'MSSQLSERVER'
                            & $optionRow 'Instance' {
                                New-UDRadioGroup -Id 'wizard-instanceType' -Value $(if ($isDefault) { 'Default' } else { 'Named' }) -Disabled:(-not $isAuthor -or $profileSet.Contains('instanceName')) -Children {
                                    New-UDRadio -Label 'Default instance (MSSQLSERVER)' -Value 'Default'
                                    New-UDRadio -Label 'Named instance' -Value 'Named'
                                } -OnChange {
                                    $stepInput = Get-SqlWizardAppStepInput -Step 3
                                    $stepInput['instanceType'] = $EventData
                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 3 -Value $stepInput -CurrentStep 3 -Confirm:$false
                                    Sync-UDElement -Id 'wizardBody'
                                }
                            } -Setting 'instanceName'
                            if (-not $isDefault) {
                                & $fieldRow 'Instance name' { New-UDTextbox -Id 'wizard-instanceName' -OnBlur $recheckOnBlur -Value $instanceName -Placeholder 'SALES' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('instanceName')) } 'Up to 16 letters, digits, or underscores' -Setting 'instanceName'
                            }

                            & $sectionTitle 'Collation'
                            & $fieldRow 'Collation' { New-UDAutocomplete -Id 'wizard-collation' -Options @(Get-SqlWizardAppCollation) -Value $answers['collation'] -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('collation')) } 'Type to search, for example Latin1_General_CI_AS' -Setting 'collation'
                            & $infoBox "The same features and collation are applied to all $($nodes.Count) node(s)."
                        }
                        4 {
                            New-UDTypography -Text '4  Service accounts and security' -Variant 'h6' -GutterBottom
                            $engineAccount = $answers['engineAccount']
                            $agentAccount = $answers['agentAccount']
                            $accountType = if ($engineAccount -is [System.Collections.IDictionary] -and $engineAccount['type']) { $engineAccount['type'] } else { 'Gmsa' }
                            & $optionRow 'Account type' {
                                New-UDRadioGroup -Id 'wizard-accountType' -Value $accountType -Disabled:(-not $isAuthor -or $profileSet.Contains('engineAccount')) -Children {
                                    New-UDRadio -Label 'gMSA (default)' -Value 'Gmsa' -Disabled:(& $isForbidden 'engineAccount' 'Gmsa')
                                    New-UDRadio -Label 'Domain user: password from a secret' -Value 'DomainUser' -Disabled:(& $isForbidden 'engineAccount' 'DomainUser')
                                    New-UDRadio -Label 'Virtual accounts (standalone only)' -Value 'Virtual' -Disabled:(& $isForbidden 'engineAccount' 'Virtual')
                                } -OnChange {
                                    $stepInput = Get-SqlWizardAppStepInput -Step 4
                                    $stepInput['accountType'] = $EventData
                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 4 -Value $stepInput -CurrentStep 4 -Confirm:$false
                                    Sync-UDElement -Id 'wizardBody'
                                }
                            } -Setting 'engineAccount'

                            $hasAgent = $answers['edition'] -ne 'Express'
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        $headers = if ($accountType -eq 'DomainUser') { 'Service', 'Account', 'Password secret' } else { 'Service', 'Account', 'Note' }
                                        foreach ($header in $headers) {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    if ($accountType -eq 'Virtual') {
                                        $virtualNames = if ($instanceName -eq 'MSSQLSERVER') { @('MSSQLSERVER', 'SQLSERVERAGENT', 'MSSQLFDLauncher') } else { @("MSSQL`$$instanceName", "SQLAgent`$$instanceName", "MSSQLFDLauncher`$$instanceName") }
                                        $services = @(@{ Name = 'Database Engine'; Account = "NT Service\$($virtualNames[0])" })
                                        if ($hasAgent) {
                                            $services += @{ Name = 'SQL Server Agent'; Account = "NT Service\$($virtualNames[1])" }
                                        }
                                        if ('FullText' -in @($answers['features'])) {
                                            $services += @{ Name = 'Full-Text'; Account = "NT Service\$($virtualNames[2])" }
                                        }
                                        foreach ($service in $services) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $service.Name }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $service.Account }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { 'Virtual account' }
                                            }
                                        }
                                    }
                                    else {
                                        $rows = @(@{ Name = 'Database Engine'; Prefix = 'engine'; Account = $engineAccount; Placeholder = $(if ($accountType -eq 'Gmsa') { 'CONTOSO\sqlsvc01$' } else { 'CONTOSO\svc-sql' }) })
                                        if ($hasAgent) {
                                            $separateAgent = $agentAccount -is [System.Collections.IDictionary] -and $engineAccount -is [System.Collections.IDictionary] -and $agentAccount['name'] -ne $engineAccount['name']
                                            $rows += @{ Name = 'SQL Server Agent'; Prefix = 'agent'; Account = $(if ($separateAgent) { $agentAccount }); Placeholder = 'empty: same as the engine' }
                                        }
                                        foreach ($row in $rows) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    New-UDElement -Tag 'div' -Content { $row.Name }
                                                    $accountOrigins = & $lockedBy "$($row.Prefix)Account"
                                                    if ($accountOrigins.Count -gt 0) { & $lockTag $accountOrigins @('engineAccount', 'agentAccount') }
                                                }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-$($row.Prefix)AccountName" -OnBlur $recheckOnBlur -Value $(if ($row.Account -is [System.Collections.IDictionary]) { $row.Account['name'] }) -Placeholder $row.Placeholder -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains("$($row.Prefix)Account")) }
                                                if ($accountType -eq 'DomainUser') {
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-$($row.Prefix)AccountSecret" -OnBlur $recheckOnBlur -Value $(if ($row.Account -is [System.Collections.IDictionary]) { $row.Account['secretName'] }) -Placeholder $(if ($row.Prefix -eq 'agent') { 'empty: same as the engine' } else { 'svc-sql-password' }) -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains("$($row.Prefix)Account")) }
                                                }
                                                else {
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content { 'gMSA; the step GmsaAccount checks it and creates it in Execute' }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            $accountNote = switch ($accountType) {
                                'Virtual' { 'Virtual accounts are the Microsoft default for a standalone server. No AD objects are needed: no gMSA request, and SPNs register under the computer account. LocalSystem and Network Service are not offered.' }
                                'Gmsa' { 'gMSA: least privilege, no password to manage, network access as the computer account. The node must be allowed to retrieve the gMSA password; PreInstall tests it.' }
                                default { 'Domain user: the passwords come from the named secrets on the run host and are never stored in the package.' }
                            }
                            & $infoBox $accountNote '#f5f3ff'

                            if ($accountType -eq 'Gmsa') {
                                & $fieldRow 'gMSA OU' { New-UDTextbox -Id 'wizard-gmsaOu' -OnBlur $recheckOnBlur -Value $answers['gmsaOu'] -Placeholder 'empty: CN=Managed Service Accounts' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('gmsaOu')) } 'Where a new gMSA goes, as a distinguished name' -Setting 'gmsaOu'
                                # Plan P46, mockup 3: who creates the gMSA, when a profile hands the AD team's steps over.
                                # Without an AD team the SQL team's run does the AD steps (plan P42), whatever a profile once set.
                                $adMode = if (@($state.OwnerTeams) -contains 'AD') { $state.ExecutionModes['AD'] } else { $null }
                                $gmsaNames = @(foreach ($account in @($engineAccount, $agentAccount)) { if ($account -is [System.Collections.IDictionary] -and $account['name']) { ([string]$account['name'] -split '\\')[-1] } }) | Sort-Object -Unique
                                $gmsaOu = if ($answers['gmsaOu']) { [string]$answers['gmsaOu'] } elseif ($answers['domain']) { 'CN=Managed Service Accounts,' + (@(([string]$answers['domain']).Split('.') | ForEach-Object -Process { "DC=$_" }) -join ',') } else { 'the Managed Service Accounts container' }
                                $nodeAccounts = (@($nodes | ForEach-Object -Process { "$($_['ComputerName'])`$" }) -join ', ')
                                if (-not $adMode -or $adMode.Mode -ceq 'Execute') {
                                    # No team takes the AD steps over, so the SQL team's run does them (plan P43): the customer needs no AD team.
                                    & $infoBox "The run creates this gMSA when it is missing (Execute$(if ($adMode) { ", from $($adMode.Origin)" } else { $(if (@($state.OwnerTeams) -contains 'AD') { ': no profile hands the AD steps to the AD team' } else { ': the customer has no AD team, so the SQL team does them' }) })): $($gmsaNames -join ', ') in $gmsaOu, allowed for $nodeAccounts, and the SPNs on it. The run identity needs the right to create gMSAs in that OU and to write their SPNs; without it, the run names the missing rights and Handoff as the way out." '#f0fdf4'
                                }
                                else {
                                    $gmsaNotice = if ($adMode.Mode -ceq 'Handoff') {
                                        "The AD team creates this gMSA (Handoff, from $($adMode.Origin)): the package carries the request `"Create the gMSA $($gmsaNames -join ', ') in $gmsaOu and allow $nodeAccounts to retrieve its password`" and the script Request-AD.ps1. The run stops before any change until it exists."
                                    }
                                    else {
                                        "The AD team provides this gMSA (Verify, from $($adMode.Origin)): the run checks before any change that $($gmsaNames -join ', ') exists and that $nodeAccounts may retrieve its password, and stops until it does. The package carries no request."
                                    }
                                    & $infoBox $gmsaNotice '#fff7e6'
                                }
                            }

                            & $optionRow 'Authentication' {
                                New-UDRadioGroup -Id 'wizard-authenticationMode' -Value $(if ($answers['authenticationMode']) { $answers['authenticationMode'] } else { 'Windows' }) -Disabled:(-not $isAuthor -or $profileSet.Contains('authenticationMode')) -Children {
                                    New-UDRadio -Label 'Windows authentication' -Value 'Windows' -Disabled:(& $isForbidden 'authenticationMode' 'Windows')
                                    New-UDRadio -Label 'Mixed mode (Windows and SQL Server logins)' -Value 'Mixed' -Disabled:(& $isForbidden 'authenticationMode' 'Mixed')
                                } -OnChange {
                                    $stepInput = Get-SqlWizardAppStepInput -Step 4
                                    $stepInput['authenticationMode'] = $EventData
                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 4 -Value $stepInput -CurrentStep 4 -Confirm:$false
                                    Sync-UDElement -Id 'wizardBody'
                                }
                            } -Setting 'authenticationMode'
                            if ($answers['authenticationMode'] -eq 'Mixed') {
                                & $fieldRow 'sa password' { New-UDTextbox -Id 'wizard-saSecretName' -OnBlur $recheckOnBlur -Value $answers['saSecretName'] -Placeholder 'sql-sa' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('saSecretName')) } 'Name of the secret on the run host' -Setting 'saSecretName'
                            }
                            & $fieldRow 'sysadmin groups' { New-UDTextbox -Id 'wizard-sysadminGroups' -OnBlur $recheckOnBlur -Value (@($answers['sysadminGroups'] | Where-Object -FilterScript { $_ }) -join ', ') -Placeholder 'CONTOSO\SQL-Admins' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('sysadminGroups')) } 'DOMAIN\group, separated by commas' -Setting 'sysadminGroups'
                        }
                        5 {
                            New-UDTypography -Text '5  Storage layout' -Variant 'h6' -GutterBottom
                            $nodesWithVolumes = @($nodes | Where-Object -FilterScript { @($_['Volumes'] | Where-Object -FilterScript { $null -ne $_ }).Count -gt 0 })
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'Purpose', 'Path', 'Volume', 'Check') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    foreach ($pathField in @(
                                            @{ Name = 'dataPath'; Label = 'Data'; Example = 'D:\MSSQL\Data' }
                                            @{ Name = 'logPath'; Label = 'Log'; Example = 'L:\MSSQL\Log' }
                                            @{ Name = 'tempDbPath'; Label = 'TempDB'; Example = 'T:\MSSQL\TempDB' }
                                            @{ Name = 'backupPath'; Label = 'Backup'; Example = 'B:\MSSQL\Backup' }
                                        )) {
                                        $pathId = "wizard-$($pathField.Name)"
                                        $letter = if ([string]$answers[$pathField.Name] -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
                                        $missingOn = @($nodesWithVolumes | Where-Object -FilterScript { $letter -and $letter -notin @($_['Volumes'] | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_['Letter']).ToUpperInvariant() }) } | ForEach-Object -Process { $_['ComputerName'] })
                                        $checkText = if (-not $letter) { '-' } elseif ($missingOn) { "Missing on $($missingOn -join ', ')" } elseif ($nodesWithVolumes.Count -gt 0) { 'OK' } else { 'Not checked' }
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                New-UDElement -Tag 'div' -Content { $pathField.Label }
                                                $pathOrigins = & $lockedBy $pathField.Name
                                                if ($pathOrigins.Count -gt 0) { & $lockTag $pathOrigins @($pathField.Name) }
                                            }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                # A path on another drive saves the step and redraws it: Volume and Check follow the drive, and a new drive adds a column to the volume check.
                                                New-UDTextbox -Id $pathId -Value $answers[$pathField.Name] -Placeholder $pathField.Example -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains($pathField.Name)) -OnBlur {
                                                    if (-not $isAuthor) {
                                                        return
                                                    }
                                                    $typed = [string](Get-UDElement -Id $pathId).value
                                                    $typedLetter = if ($typed -match '^\s*([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
                                                    $errorsShown = @($Session:SqlWizardErrors[$DefinitionId]).Count -gt 0
                                                    if ($typedLetter -ne $letter -or $errorsShown) {
                                                        $pathResult = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 5 -Value (Get-SqlWizardAppStepInput -Step 5 -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep 5 -Confirm:$false
                                                        if ($errorsShown) {
                                                            $Session:SqlWizardErrors[$DefinitionId] = @($pathResult.Errors)
                                                        }
                                                        Sync-UDElement -Id $(if ($typedLetter -ne $letter) { 'wizardBody' } else { 'wizardErrors' })
                                                    }
                                                }
                                            }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $(if ($letter) { "$($letter):" } else { '-' }) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $checkText }
                                        }
                                    }
                                }
                            }
                            & $optionRow 'Allocation unit' {
                                New-UDCheckBox -Id 'wizard-checkAllocationUnit' -Label 'Check 64 KB on the data, log, and TempDB volumes' -Checked $(if ($null -ne $answers['checkAllocationUnit']) { [bool]$answers['checkAllocationUnit'] } else { $true }) -Disabled:(-not $isAuthor -or $profileSet.Contains('checkAllocationUnit'))
                            } 'PreInstall step; warns, never formats' -Setting 'checkAllocationUnit'
                            & $infoBox 'Each path must be on a drive every node has. Enter the volume sizes in the volume check per node on the right, or look them up; a node without sizes is not checked.'
                        }
                        6 {
                            New-UDTypography -Text '6  Network' -Variant 'h6' -GutterBottom
                            # The SPNs follow the port as typed, not only the saved one (owner, 2026-12-25).
                            $portOnBlur = {
                                if ($savesInput -and @($Session:SqlWizardErrors[$DefinitionId]).Count -gt 0) {
                                    $recheck = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -CurrentStep $current -Confirm:$false
                                    $Session:SqlWizardErrors[$DefinitionId] = @($recheck.Errors)
                                    Sync-UDElement -Id 'wizardErrors'
                                }
                                if (-not $Session:SqlWizardSpnPort) { $Session:SqlWizardSpnPort = @{} }
                                $Session:SqlWizardSpnPort[$DefinitionId] = [string](Get-UDElement -Id 'wizard-tcpPort').value
                                Sync-UDElement -Id 'wizard-spn-section'
                            }
                            if ($Session:SqlWizardSpnPort) { $Session:SqlWizardSpnPort.Remove($DefinitionId) }
                            & $fieldRow 'TCP port' { New-UDTextbox -Id 'wizard-tcpPort' -OnBlur $portOnBlur -Value $(if ($null -ne $answers['tcpPort']) { [string]$answers['tcpPort'] } else { '1433' }) -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('tcpPort')) } 'Static; 1024 to 65535, not 1434, 5985, or 5986' -Setting 'tcpPort'
                            & $optionRow 'Firewall and SPNs' {
                                New-UDCheckBox -Id 'wizard-openFirewall' -Label 'Create a Windows firewall rule for the port' -Checked $(if ($null -ne $answers['openFirewall']) { [bool]$answers['openFirewall'] } else { $true }) -Disabled:(-not $isAuthor -or $profileSet.Contains('openFirewall'))
                                New-UDCheckBox -Id 'wizard-registerSpn' -Label 'Take care of the SPNs: register, check, or request them by the AD team''s mode' -Checked $(if ($null -ne $answers['registerSpn']) { [bool]$answers['registerSpn'] } else { $true }) -Disabled:(-not $isAuthor -or $profileSet.Contains('registerSpn'))
                            } -Setting 'openFirewall', 'registerSpn'
                            & $sectionTitle 'TLS certificate'
                            & $fieldRow 'Thumbprint' { New-UDTextbox -Id 'wizard-tlsThumbprint' -OnBlur $recheckOnBlur -Value $answers['tlsThumbprint'] -Placeholder 'optional' -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains('tlsThumbprint')) } 'Certificate in the machine store of every node; empty: none' -Setting 'tlsThumbprint'

                            & $sectionTitle 'Service principal names'
                            $savedPort = if ($null -ne $answers['tcpPort']) { $answers['tcpPort'] } else { 1433 }
                            $engineAccount = $answers['engineAccount']
                            $spnAccount = if ($engineAccount -is [System.Collections.IDictionary] -and $engineAccount['type'] -ne 'Virtual' -and $engineAccount['name']) { $engineAccount['name'] } else { 'computer account' }
                            # The Spn step belongs to the team AD (plan P46): its mode decides who registers the SPNs.
                            $spnTeamMode = if (@($state.OwnerTeams) -contains 'AD') { $state.ExecutionModes['AD'] } else { $null }
                            $spnMode = if ($answers['registerSpn'] -eq $false) {
                                'Not handled: the Spn step is off'
                            }
                            elseif ($spnTeamMode -and $spnTeamMode.Mode -ceq 'Handoff') {
                                'Request to the AD team'
                            }
                            elseif ($spnTeamMode -and $spnTeamMode.Mode -ceq 'Verify') {
                                'Checked; the AD team registers'
                            }
                            else {
                                'Registered by the run, else reported'
                            }
                            if ($answers['registerSpn'] -ne $false) {
                                $spnNotice = if ($spnTeamMode -and $spnTeamMode.Mode -ceq 'Handoff') {
                                    "The AD team registers these SPNs (Handoff, from $($spnTeamMode.Origin)): the package carries the request in prerequisites/requests.md and the commands in Request-AD.ps1. The run stops before any change until they are registered."
                                }
                                elseif ($spnTeamMode -and $spnTeamMode.Mode -ceq 'Verify') {
                                    "The AD team registers these SPNs (Verify, from $($spnTeamMode.Origin)): the run checks before any change that $spnAccount holds them and stops until it does. The package carries no request."
                                }
                                else {
                                    "The run registers the missing SPNs on $spnAccount (Execute). The run identity needs the right to write SPNs on that account; without it the run warns with the setspn commands and names Handoff for the AD team."
                                }
                                & $infoBox $spnNotice $(if ($spnTeamMode -and $spnTeamMode.Mode -cne 'Execute') { '#fff7e6' } else { '#f0fdf4' })
                            }
                            New-UDDynamic -Id 'wizard-spn-section' -Content {
                            $typedPort = if ($Session:SqlWizardSpnPort) { [string]$Session:SqlWizardSpnPort[$DefinitionId] } else { '' }
                            $port = if ($typedPort -match '^\d{1,5}$') { [int]$typedPort } else { $savedPort }
                            $spnRows = @(foreach ($node in $nodes) {
                                    $hostName = if ($answers['domain']) { "$($node['ComputerName']).$($answers['domain'])" } else { $node['ComputerName'] }
                                    $instanceSpn = if ($instanceName -eq 'MSSQLSERVER') { "MSSQLSvc/$hostName" } else { "MSSQLSvc/$($hostName):$instanceName" }
                                    "MSSQLSvc/$($hostName):$port"
                                    $instanceSpn
                                })
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'SPN', 'Account', 'Mode', 'In AD') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    for ($spnIndex = 0; $spnIndex -lt $spnRows.Count; $spnIndex++) {
                                        $spn = $spnRows[$spnIndex]
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spn }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spnAccount }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spnMode }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDElement -Tag 'span' -Id "wizard-spn-$spnIndex-ad" -Content { 'Not checked' } }
                                        }
                                    }
                                }
                            }
                            New-UDElement -Tag 'div' -Id 'wizard-spn-advice' -Content { }
                            if ($isAuthor -and $nodes.Count -gt 0 -and $answers['domain']) {
                                New-UDButton -Text 'Check in AD' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                    $computerNames = @($nodes | ForEach-Object -Process { [string]$_['ComputerName'] })
                                    $engine = if ($engineAccount -is [System.Collections.IDictionary]) { $engineAccount } else { @{ type = 'Virtual' } }
                                    try {
                                        $checks = @(Get-SqlWizardAppSpnCheck -Domain $answers['domain'] -ComputerName $computerNames -InstanceName $instanceName -TcpPort ([int]$port) -EngineAccount $engine)
                                        for ($checkIndex = 0; $checkIndex -lt $checks.Count; $checkIndex++) {
                                            $check = $checks[$checkIndex]
                                            $text = switch ($check.Status) {
                                                'Free' { 'Not registered yet' }
                                                'Registered' { 'Registered on the service account' }
                                                default { "Conflict: on $(@($check.Holder) -join ', ')" }
                                            }
                                            Set-UDElement -Id "wizard-spn-$checkIndex-ad" -Content { $text }
                                        }
                                        $conflicts = @($checks | Where-Object -FilterScript { $_.Status -eq 'Conflict' })
                                        Set-UDElement -Id 'wizard-spn-advice' -Content {
                                            if ($conflicts.Count -gt 0) {
                                                $commands = @($conflicts | ForEach-Object -Process { $_.Command; "setspn -S $($_.Spn) $(if ($engine['type'] -eq 'Virtual') { "$($_.ComputerName)`$" } else { $engine['name'] })" })
                                                New-UDAlert -Severity 'warning' -Title 'Another account holds some of these SPNs' -Content {
                                                    New-UDTypography -Text 'AD refuses a duplicate SPN, and Windows logins to the instance would fail with Cannot generate SSPI context, so the install stops at the Spn step. Ask the AD team to move them before the install:' -Variant 'body2'
                                                    New-UDElement -Tag 'pre' -Attributes @{ style = @{ margin = '8px 0 0 0'; whiteSpace = 'pre-wrap' } } -Content { $commands -join "`n" }
                                                }
                                            }
                                        }
                                        Show-UDToast -Message $(if ($conflicts.Count -gt 0) { "$($conflicts.Count) SPN(s) are held by another account." } else { 'No SPN is held by another account.' })
                                    }
                                    catch {
                                        Show-UDToast -Message $_.Exception.Message -Duration 10000
                                    }
                                }
                                New-UDTypography -Text 'Reads AD as the PSU service account; nothing is changed. Uses the port above and the saved accounts.' -Variant 'caption' -Sx @{ color = 'text.secondary'; ml = 1 }
                            }
                            }
                        }
                        8 {
                            New-UDTypography -Text '8  Instance configuration' -Variant 'h6' -GutterBottom
                            New-UDTypography -Text 'Leave a field empty to keep the default shown in it. Computed defaults are recomputed from the real hardware during the install; a value you enter applies to every node as entered.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 2 }
                            $computedDefaults = @($state.ComputedDefaults)
                            $computedValue = {
                                param ($Property)
                                $values = @($computedDefaults | ForEach-Object -Process { $_.$Property } | Where-Object -FilterScript { $null -ne $_ } | Select-Object -Unique)
                                if ($values.Count -eq 1) { "$($values[0]) (computed)" } elseif ($values.Count -gt 1) { 'computed per node' } else { 'computed at run time' }
                            }
                            $memoryNote = 'computed per node'
                            if ($nodes.Count -eq 1 -and ($nodes[0]['MemoryGB'] -is [int] -or $nodes[0]['MemoryGB'] -is [long]) -and $null -ne $computedDefaults[0].MaxMemoryMB) {
                                $memoryNote = "computed: RAM $($nodes[0]['MemoryGB']) GB - $([long]$nodes[0]['MemoryGB'] * 1024 - $computedDefaults[0].MaxMemoryMB) MB for the OS"
                            }
                            foreach ($field in @(
                                    @{ Name = 'maxMemoryMB'; Label = 'Max server memory (MB)'; Placeholder = (& $computedValue 'MaxMemoryMB'); Note = $memoryNote }
                                    @{ Name = 'maxDop'; Label = 'MAXDOP'; Placeholder = (& $computedValue 'MaxDop'); Note = 'computed: logical cores, at most 8' }
                                    @{ Name = 'costThreshold'; Label = 'Cost threshold for parallelism'; Placeholder = '5 (SQL Server default)'; Note = '0 to 32767' }
                                    @{ Name = 'tempDbFileCount'; Label = 'TempDB data files'; Placeholder = (& $computedValue 'TempDbFileCount'); Note = 'computed: logical cores, at most 8' }
                                    @{ Name = 'tempDbFileSizeMB'; Label = 'TempDB file size (MB)'; Placeholder = '8 (setup default)'; Note = '8 to 1048576' }
                                    @{ Name = 'errorLogCount'; Label = 'Error log files'; Placeholder = '6 (SQL Server default)'; Note = '6 to 99' }
                                )) {
                                & $fieldRow $field.Label { New-UDTextbox -Id "wizard-$($field.Name)" -OnBlur $recheckOnBlur -Value $(if ($null -ne $answers[$field.Name]) { [string]$answers[$field.Name] }) -Placeholder $field.Placeholder -FullWidth -Disabled:(-not $isAuthor -or $profileSet.Contains($field.Name)) } $field.Note -Setting $field.Name
                            }
                            $tools = @($answers['optionalTools'])
                            # Packages carry the customer's tool archives (its own or the MSP's, plan P57); a chosen tool without one blocks Generate.
                            $software = Get-SqlWizardAppCustomerSoftware -CustomerId $state.Definition.CustomerId
                            $softwarePage = if ($software.ManagedBy -eq 'Customer') { "the customer's Admin role adds it on Customer > Software" } else { 'an administrator adds it on Administration > Software' }
                            $missingArchives = @($software.Archives | Where-Object -FilterScript { -not $_.Present } | ForEach-Object -Process { $_.Label })
                            $ownArchives = @($software.Archives | Where-Object -FilterScript { $_.Source -eq 'Own' -and $_.Present } | ForEach-Object -Process { $_.Label })
                            $toolNote = if ($missingArchives.Count -gt 0) { "No archive yet for $($missingArchives -join ', '): a package that chooses it is not generated until $softwarePage." } else { "The package carries the archives$(if ($ownArchives.Count -gt 0) { " ($($state.Definition.CustomerName)'s own for $($ownArchives -join ', '))" }), so the run host needs no internet." }
                            & $optionRow 'Optional tooling' {
                                New-UDCheckBox -Id 'wizard-tool-MaintenanceSolution' -Label 'Ola Hallengren maintenance solution' -Checked ('MaintenanceSolution' -in $tools) -Disabled:(-not $isAuthor -or $profileSet.Contains('optionalTools') -or ('MaintenanceSolution' -notin $tools -and (& $isForbidden 'optionalTools' 'MaintenanceSolution')))
                                New-UDCheckBox -Id 'wizard-tool-WhoIsActive' -Label 'sp_WhoIsActive' -Checked ('WhoIsActive' -in $tools) -Disabled:(-not $isAuthor -or $profileSet.Contains('optionalTools') -or ('WhoIsActive' -notin $tools -and (& $isForbidden 'optionalTools' 'WhoIsActive')))
                                New-UDCheckBox -Id 'wizard-tool-FirstResponderKit' -Label 'First Responder Kit' -Checked ('FirstResponderKit' -in $tools) -Disabled:(-not $isAuthor -or $profileSet.Contains('optionalTools') -or ('FirstResponderKit' -notin $tools -and (& $isForbidden 'optionalTools' 'FirstResponderKit')))
                            } $toolNote -Setting 'optionalTools'
                            # SSMS installs from the customer's layout share and the version it requires (its own or the global one, plan P26).
                            $ssmsShare = $software.LayoutPath
                            $ssmsMissing = @(
                                if (-not $software.RequiredSsms) { 'the required SSMS version' }
                                if (-not $ssmsShare) { 'the customer''s SSMS layout share' }
                            )
                            $ssmsSetter = if ($software.ManagedBy -eq 'Customer') { "the customer's Admin role sets $($ssmsMissing -join ' and ') on Customer > Software" } else { "an administrator sets $($ssmsMissing -join ' and ') on Administration > Software" }
                            $ssmsNote = if ($ssmsMissing.Count -gt 0) {
                                "Not ready for $($state.Definition.CustomerName): $ssmsSetter; until then a package that installs SSMS is not generated."
                            }
                            else {
                                "Installs or updates to SSMS $($software.RequiredSsms)$(if ($software.SsmsSource -eq 'Own') { " ($($state.Definition.CustomerName)'s own version)" }) from $ssmsShare. Every run reports the SSMS version of each node, also without this option."
                            }
                            & $optionRow 'SSMS' {
                                New-UDCheckBox -Id 'wizard-installSsms' -Label 'Install SQL Server Management Studio 22' -Checked ([bool]$answers['installSsms']) -Disabled:(-not $isAuthor -or $profileSet.Contains('installSsms'))
                            } $ssmsNote -Setting 'installSsms'
                        }
                        9 {
                            New-UDTypography -Text '9  Custom steps' -Variant 'h6' -GutterBottom
                            $customerName = $state.Definition.CustomerName
                            New-UDTypography -Text "Steps enabled for $customerName. Tick the ones this definition runs; the order inside a phase comes from the step. Built-in steps run in every package and show in grey." -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 2 }
                            if (@($stepChoices | Where-Object -FilterScript { -not $_.BuiltIn }).Count -eq 0) {
                                New-UDAlert -Severity 'info' -Dense -Text "No custom steps are enabled for $customerName. A step maintainer of the customer enables them on the Steps page; until then the package runs the built-in steps only."
                            }
                            $modeNote = @{
                                Execute = 'Execute runs Set when Test finds a difference.'
                                Verify  = 'Verify runs Test only and reports a difference.'
                                Handoff = 'Handoff runs Test only and writes a request for the owner team when something differs.'
                            }
                            $tag = {
                                param ([string]$Text)
                                New-UDElement -Tag 'span' -Attributes @{ style = @{ border = '1px solid #cbd5e1'; borderRadius = '4px'; padding = '0 5px'; fontSize = '12px'; color = '#475569'; whiteSpace = 'nowrap'; backgroundColor = '#ffffff' } } -Content { $Text }
                            }
                            foreach ($phaseName in @($stepChoices | ForEach-Object -Process { [string]$_.Phase } | Select-Object -Unique)) {
                                New-UDTypography -Text $(if ($phaseName) { $phaseName.ToUpperInvariant() } else { 'NOT IN THE LIBRARY' }) -Variant 'body2' -Sx @{ fontWeight = 600; letterSpacing = '0.04em'; color = '#334155'; mt = 2; mb = 0.5 }
                                # Built-in steps that follow each other share one grey row.
                                $groups = [System.Collections.Generic.List[object]]::new()
                                foreach ($phaseChoice in @($stepChoices | Where-Object -FilterScript { [string]$_.Phase -eq $phaseName })) {
                                    if ($phaseChoice.BuiltIn -and $groups.Count -gt 0 -and $groups[-1].BuiltIn) {
                                        $groups[-1].Items.Add($phaseChoice)
                                    }
                                    elseif ($phaseChoice.BuiltIn) {
                                        $groups.Add([pscustomobject]@{ BuiltIn = $true; Items = [System.Collections.Generic.List[object]]@($phaseChoice) })
                                    }
                                    else {
                                        $groups.Add([pscustomobject]@{ BuiltIn = $false; Items = @($phaseChoice) })
                                    }
                                }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ borderLeft = '2px solid #e2e8f0'; marginLeft = '6px'; paddingLeft = '16px' } } -Content {
                                    foreach ($group in $groups) {
                                        if ($group.BuiltIn) {
                                            # One grey line per built-in step (owner, 2026-12-25): the lock, the name, what it does, and for a step of another team its team and mode.
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ padding = '4px 0' } } -Content {
                                                foreach ($builtInStep in $group.Items) {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '10px'; color = '#64748b'; fontSize = '14px'; padding = '3px 0' } } -Content {
                                                        New-UDElement -Tag 'span' -Attributes @{ title = 'Built-in step: runs in every package'; style = @{ color = '#d97706'; width = '14px'; flexShrink = '0' } } -Content { New-UDIcon -Icon 'Lock' -Size 'xs' }
                                                        New-UDElement -Tag 'span' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '8px'; width = '460px'; flexShrink = '0' } } -Content {
                                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#334155'; fontWeight = '500' } } -Content { $builtInStep.Name }
                                                            # A built-in step of another team shows its team and the mode right after its name (plan P44, owner 2026-12-25); without that team the SQL team runs it (P42).
                                                            if ($builtInStep.OwnerTeam -and $builtInStep.OwnerTeam -ne 'SQL') {
                                                                $builtInModeText = if (@($state.OwnerTeams) -notcontains $builtInStep.OwnerTeam) {
                                                                    "Execute · SQL team, no $($builtInStep.OwnerTeam) team added"
                                                                }
                                                                elseif ($builtInStep.ModeLocked) {
                                                                    "team $($builtInStep.OwnerTeam) · $($builtInStep.Mode) · $($builtInStep.ModeOrigin)"
                                                                }
                                                                else {
                                                                    "team $($builtInStep.OwnerTeam) · $($builtInStep.Mode), no profile sets a mode"
                                                                }
                                                                New-UDElement -Tag 'span' -Attributes @{ style = @{ flexShrink = '0'; fontSize = '12px'; fontWeight = '600'; color = '#a16207'; backgroundColor = '#fff7e6'; border = '1px solid #f3d38a'; borderRadius = '10px'; padding = '0 8px' } } -Content { $builtInModeText }
                                                            }
                                                        }
                                                        New-UDElement -Tag 'span' -Attributes @{ title = $builtInStep.Description; style = @{ flex = '1'; minWidth = '0'; overflow = 'hidden'; textOverflow = 'ellipsis'; whiteSpace = 'nowrap'; fontSize = '13px' } } -Content { $builtInStep.Description }
                                                    }
                                                }
                                            }
                                            continue
                                        }
                                        $choice = $group.Items[0]
                                        $key = $choice.Key
                                        $runnable = $choice.Applicable -and $choice.Choosable
                                        $shown = $choice.Selected -and $runnable
                                        $cardStyle = @{ border = $(if ($choice.Selected) { '2px solid #1f3a5f' } else { '1px solid #e5e7eb' }); borderRadius = '6px'; padding = '4px 12px 8px 4px'; margin = '6px 0'; backgroundColor = '#ffffff' }
                                        if (-not $runnable -and -not $choice.Selected) {
                                            $cardStyle['opacity'] = '0.6'
                                        }
                                        New-UDElement -Tag 'div' -Attributes @{ style = $cardStyle } -Content {
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'flex-start'; gap = '4px' } } -Content {
                                                New-UDCheckBox -Id "step9-$key-on" -Checked $choice.Selected -Disabled:(-not $isAuthor -or (-not $runnable -and -not $choice.Selected)) -OnChange {
                                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 9 -Value (Get-SqlWizardAppStepInput -Step 9 -CustomStep $customStepFields) -CurrentStep 9 -Confirm:$false
                                                    $Session:SqlWizardErrors[$DefinitionId] = @()
                                                    Sync-UDElement -Id 'wizardBody'
                                                }
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ flexGrow = '1'; paddingTop = '9px' } } -Content {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; flexWrap = 'wrap'; gap = '6px' } } -Content {
                                                        New-UDElement -Tag 'span' -Attributes @{ style = @{ fontWeight = '700'; fontSize = '15px' } } -Content { $choice.Name }
                                                        if ($choice.Version) { & $tag $choice.Version }
                                                        if ($choice.ModuleName) { & $tag $choice.ModuleName }
                                                        if ($choice.OwnerTeam) { & $tag "team $($choice.OwnerTeam)" }
                                                        if ($choice.Version) { & $tag "order $($choice.Order)" }
                                                        if ($choice.State -eq 'Deprecated') { & $tag 'deprecated' }
                                                    }
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '14px'; color = '#475569'; marginTop = '2px' } } -Content { $choice.Description }
                                                    if ($choice.Reason) {
                                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '13px'; marginTop = '2px'; color = $(if ($choice.Selected) { '#b91c1c' } else { '#64748b' }) } } -Content {
                                                            if ($choice.Selected) { "$($choice.Reason) Untick the step to save the definition." } else { $choice.Reason }
                                                        }
                                                    }
                                                }
                                                if ($choice.Version) {
                                                    $detailStep = $choice
                                                    New-UDButton -Text 'Details' -Variant 'text' -Size 'small' -Style @{ marginTop = '6px' } -OnClick {
                                                        $readme = try { Get-SqlWizardAppStepReadme -StepVersionId $detailStep.Id } catch { '' }
                                                        Show-UDModal -FullWidth -MaxWidth 'md' -Header { New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children { New-UDTypography -Text $detailStep.Name -Variant 'h6'; New-UDChip -Label $detailStep.Version -Size 'small' -Color 'primary' -Variant 'outlined' } } -Content {
                                                            Show-SqlWizardAppStepDetail -Step $detailStep -Readme $readme
                                                        } -Footer {
                                                            New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                                        }
                                                    }
                                                }
                                            }
                                            # A newer enabled version is offered, never applied on its own (plan P40).
                                            if ($choice.Selected -and $choice.NewerVersion) {
                                                $useOldId = $choice.Id
                                                $useNewId = $choice.NewerId
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; flexWrap = 'wrap'; gap = '12px'; backgroundColor = '#eff6ff'; border = '1px solid #bfdbfe'; borderRadius = '6px'; padding = '6px 12px'; margin = '6px 0 0 42px'; fontSize = '13px'; color = '#1e3a8a' } } -Content {
                                                    New-UDElement -Tag 'span' -Content { "Version $($choice.NewerVersion) is enabled for $customerName. This definition keeps $($choice.Version) until you switch; parameters with the same name keep their values." }
                                                    if ($isAuthor) {
                                                        New-UDButton -Text "Use $($choice.NewerVersion)" -Variant 'outlined' -Size 'small' -OnClick {
                                                            $useInput = Get-SqlWizardAppStepInput -Step 9 -CustomStep $customStepFields
                                                            foreach ($useEntry in @($useInput['customSteps'])) {
                                                                if ($useEntry['stepVersionId'] -eq $useOldId) {
                                                                    $useEntry['stepVersionId'] = $useNewId
                                                                    $useEntry['on'] = $true
                                                                }
                                                            }
                                                            $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 9 -Value $useInput -CurrentStep 9 -Confirm:$false
                                                            $Session:SqlWizardErrors[$DefinitionId] = @()
                                                            Sync-UDElement -Id 'wizardBody'
                                                        }
                                                    }
                                                }
                                            }
                                            if ($shown) {
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = '#f8fafc'; borderRadius = '6px'; padding = '10px 14px 2px 14px'; margin = '8px 0 2px 42px' } } -Content {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '16px'; marginBottom = '10px' } } -Content {
                                                        New-UDTypography -Text 'Mode' -Variant 'body2' -Style @{ width = '180px'; flexShrink = '0'; fontWeight = '600' }
                                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '340px'; flexShrink = '0' } } -Content {
                                                            # A mode a chosen profile sets for the step's team wins and shows read-only (plan P44).
                                                            New-UDRadioGroup -Id "step9-$key-mode" -Value $choice.Mode -Disabled:(-not $isAuthor -or $choice.ModeLocked) -Sx @{ flexDirection = 'row' } -Children {
                                                                foreach ($executionMode in @($choice.ExecutionModes)) {
                                                                    New-UDRadio -Label $executionMode -Value $executionMode
                                                                }
                                                            }
                                                            if ($choice.ModeLocked) {
                                                                New-UDTypography -Text "From $($choice.ModeOrigin) (team $($choice.OwnerTeam))" -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block' }
                                                            }
                                                        }
                                                        if ($choice.ModeLocked) {
                                                            New-UDTypography -Text "The profile $($choice.ModeOrigin) sets the mode of the team $($choice.OwnerTeam). $($modeNote[$choice.Mode])" -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                                        }
                                                        else {
                                                            New-UDTypography -Text $(@($choice.ExecutionModes | ForEach-Object -Process { $modeNote[$_] }) -join ' ') -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                                        }
                                                    }
                                                    foreach ($parameterDefinition in @($choice.Parameters | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                                                        $parameterName = [string]$parameterDefinition['Name']
                                                        $parameterType = [string]$parameterDefinition['Type']
                                                        $parameterValue = $choice.Values[$parameterName]
                                                        $parameterId = "step9-$key-param-$parameterName"
                                                        $parameterNote = @(
                                                            if ($parameterDefinition['Required']) { 'Required.' } else { 'Optional.' }
                                                            if ($parameterType -eq 'string[]') { 'One per line.' }
                                                            if ($parameterType -eq 'int') { 'A whole number.' }
                                                            [string]$parameterDefinition['Help']
                                                        ) -join ' '
                                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'flex-start'; gap = '16px'; marginBottom = '10px' } } -Content {
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '180px'; flexShrink = '0'; paddingTop = '9px' } } -Content {
                                                                New-UDTypography -Text $(if ($parameterDefinition['Label']) { [string]$parameterDefinition['Label'] } else { $parameterName }) -Variant 'body2' -Style @{ fontWeight = '600' }
                                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '12px'; color = '#64748b'; fontFamily = 'Consolas, monospace' } } -Content { "$parameterName ($parameterType)" }
                                                            }
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '340px'; flexShrink = '0' } } -Content {
                                                                switch ($parameterType) {
                                                                    'bool' { New-UDCheckBox -Id $parameterId -Label 'Yes' -Checked ([bool]$parameterValue) -Disabled:(-not $isAuthor) }
                                                                    'string[]' { New-UDTextbox -Id $parameterId -Multiline -Rows 3 -FullWidth -Value $(@($parameterValue | Where-Object -FilterScript { $null -ne $_ }) -join "`n") -Disabled:(-not $isAuthor) }
                                                                    default { New-UDTextbox -Id $parameterId -FullWidth -Value $(if ($null -ne $parameterValue) { [string]$parameterValue }) -Disabled:(-not $isAuthor) }
                                                                }
                                                            }
                                                            New-UDTypography -Text $parameterNote -Variant 'caption' -Sx @{ color = 'text.secondary'; pt = 1 }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        10 {
                            New-UDTypography -Text '10  Review and validate' -Variant 'h6' -GutterBottom
                            $review = Get-SqlWizardAppReview -DefinitionId $DefinitionId
                            $resultStyle = @{
                                Passed  = @{ backgroundColor = '#dcfce7'; color = '#166534' }
                                Warning = @{ backgroundColor = '#fef3c7'; color = '#92400e' }
                                Failed  = @{ backgroundColor = '#fee2e2'; color = '#991b1b' }
                            }

                            & $sectionTitle 'Policy and topology checks'
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in @{ Text = 'Check'; Width = '55%' }, @{ Text = 'Result'; Width = '120px' }, @{ Text = 'Detail'; Width = 'auto' }) {
                                            New-UDElement -Tag 'th' -Attributes @{ style = $headStyle.style + @{ width = $header.Width } } -Content { $header.Text }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    foreach ($check in $review.Checks) {
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $check.Check }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                New-UDElement -Tag 'span' -Attributes @{ style = $resultStyle[$check.Result] + @{ borderRadius = '10px'; padding = '2px 10px'; fontSize = '12px'; fontWeight = '600' } } -Content { $check.Result }
                                            }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { [string]$check.Detail }
                                        }
                                    }
                                }
                            }

                            if ($review.Errors.Count -gt 0) {
                                & $sectionTitle 'Errors to fix'
                                New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                    New-UDElement -Tag 'thead' -Content {
                                        New-UDElement -Tag 'tr' -Content {
                                            foreach ($header in 'Step', 'Field', 'Problem') {
                                                New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                            }
                                        }
                                    }
                                    New-UDElement -Tag 'tbody' -Content {
                                        foreach ($reviewError in $review.Errors) {
                                            $errorStep = [int]$reviewError.Step
                                            $stepReady = @($wizardSteps | Where-Object -FilterScript { $_.Number -eq $errorStep -and $_.Ready }).Count -gt 0
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    if ($stepReady) {
                                                        New-UDButton -Text "Step $errorStep" -Variant 'text' -Size 'small' -OnClick {
                                                            $Session:SqlWizardStep[$DefinitionId] = $errorStep
                                                            $Session:SqlWizardErrors[$DefinitionId] = @()
                                                            Sync-UDElement -Id 'wizardBody'
                                                        }
                                                    }
                                                    else {
                                                        "Step $errorStep"
                                                    }
                                                }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { [string]$reviewError.Field }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { [string]$reviewError.Message }
                                            }
                                        }
                                    }
                                }
                            }

                            # Policy violations (plan P34): one row per broken rule and value; nodes that break it the same way share the row.
                            $violations = @($review.Violations)
                            if ($violations.Count -gt 0) {
                                & $sectionTitle "Policy violations ($($violations.Count))"
                                $chip = {
                                    param ([string]$Text, [hashtable]$Colors, [switch]$Lock)
                                    New-UDElement -Tag 'span' -Attributes @{ style = $Colors + @{ display = 'inline-flex'; alignItems = 'center'; gap = '5px'; borderRadius = '10px'; padding = '1px 8px'; fontSize = '11px'; fontWeight = '600'; whiteSpace = 'nowrap'; marginLeft = '8px' } } -Content {
                                        if ($Lock) { New-UDIcon -Icon 'Lock' -Size 'xs' }
                                        $Text
                                    }
                                }
                                $valueColors = @{
                                    Definition = @{ backgroundColor = '#e0e7ff'; color = '#3730a3' }
                                    Computed   = @{ backgroundColor = '#f3e8ff'; color = '#6b21a8' }
                                    Default    = @{ backgroundColor = '#f3f4f6'; color = '#4b5563' }
                                    Node       = @{ backgroundColor = '#e0f2fe'; color = '#075985' }
                                }
                                New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                    New-UDElement -Tag 'thead' -Content {
                                        New-UDElement -Tag 'tr' -Content {
                                            foreach ($header in @{ Text = 'Node'; Width = '16%' }, @{ Text = 'Setting'; Width = '20%' }, @{ Text = 'Value and where it comes from'; Width = '28%' }, @{ Text = 'Rule and its layer'; Width = 'auto' }) {
                                                New-UDElement -Tag 'th' -Attributes @{ style = $headStyle.style + @{ width = $header.Width } } -Content { $header.Text }
                                            }
                                        }
                                    }
                                    New-UDElement -Tag 'tbody' -Content {
                                        foreach ($group in @($violations | Group-Object -Property Setting, Type, RuleOrigin, Value, ValueOrigin)) {
                                            $violation = $group.Group[0]
                                            $violationStep = [int]$violation.Step
                                            $stepReady = @($wizardSteps | Where-Object -FilterScript { $_.Number -eq $violationStep -and $_.Ready }).Count -gt 0
                                            New-UDElement -Tag 'tr' -Attributes @{ style = @{ backgroundColor = '#fef2f2' } } -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { @($group.Group.ComputerName | Select-Object -Unique) -join ', ' }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    New-UDElement -Tag 'div' -Content { $violation.Label }
                                                    if ($stepReady) {
                                                        New-UDButton -Text "Step $violationStep" -Variant 'text' -Size 'small' -OnClick {
                                                            $Session:SqlWizardStep[$DefinitionId] = $violationStep
                                                            $Session:SqlWizardErrors[$DefinitionId] = @()
                                                            Sync-UDElement -Id 'wizardBody'
                                                        }
                                                    }
                                                }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    New-UDElement -Tag 'span' -Content { [string]$violation.Value }
                                                    if ($violation.ValueOrigin) {
                                                        $colors = if ($valueColors.ContainsKey([string]$violation.ValueOrigin)) { $valueColors[[string]$violation.ValueOrigin] } else { @{ backgroundColor = '#fef3c7'; color = '#92400e' } }
                                                        & $chip ([string]$violation.ValueOrigin) $colors
                                                    }
                                                }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    New-UDElement -Tag 'span' -Attributes @{ style = @{ fontWeight = '600' } } -Content { [string]$violation.Rule }
                                                    & $chip ([string]$violation.RuleOrigin) @{ backgroundColor = '#e8eef6'; color = '#1f3a5f' } -Lock
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '12px'; color = '#4b5563'; marginTop = '2px' } } -Content { [string]$violation.Message }
                                                }
                                            }
                                        }
                                    }
                                }
                                New-UDTypography -Text 'Change the value on its step, or ask the owner of the rule to change the profile. The rules apply as they are today, also to versions saved before.' -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; mb = 1 }
                            }

                            $changeTitle = if ($review.LatestVersion -gt 0) { "Changes since version $($review.LatestVersion)" } else { 'Changes' }
                            & $sectionTitle $changeTitle
                            if ($review.LatestVersion -eq 0) {
                                New-UDTypography -Text 'No version is saved yet; generating saves version 1.' -Variant 'body2'
                            }
                            elseif ($review.Changes.Count -eq 0) {
                                New-UDTypography -Text "No changes: the draft matches version $($review.LatestVersion)." -Variant 'body2'
                            }
                            else {
                                # Only changes that reach the server go into the table; own values a profile overrides and profile values a later
                                # layer overrides follow as one grey note (owner, 2026-12-20).
                                $allDetails = @($review.ChangeDetails)
                                $changeDetails = @($allDetails | Where-Object -FilterScript { -not $_.NoEffect })
                                $quietDetails = @($allDetails | Where-Object -FilterScript { $_.NoEffect })
                                $joinNames = {
                                    param ([string[]]$Name)
                                    if ($Name.Count -le 1) { $Name -join '' } else { "$(($Name | Select-Object -SkipLast 1) -join ', ') and $($Name[-1])" }
                                }
                                $kindStyle = @{
                                    Changed = @{ Cell = '#fffbeb'; Back = '#e8eef6'; Text = '#1f3a5f'; Word = 'changed' }
                                    Added   = @{ Cell = '#ecfdf3'; Back = '#ecfdf3'; Text = '#15803d'; Word = 'added' }
                                    Removed = @{ Cell = '#fef2f2'; Back = '#fef2f2'; Text = '#b91c1c'; Word = 'removed' }
                                }
                                if ($changeDetails.Count -eq 0) {
                                    New-UDTypography -Text 'Nothing that changes the server; the draft only cleans up stored values.' -Variant 'body2' -Sx @{ mb = 1 }
                                }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; gap = '10px'; marginBottom = '12px' } } -Content {
                                    foreach ($kind in 'Changed', 'Added', 'Removed') {
                                        $kindCount = @($changeDetails | Where-Object -Property Kind -EQ $kind).Count
                                        if ($kindCount -gt 0) {
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = $kindStyle[$kind].Back; color = $kindStyle[$kind].Text; borderRadius = '6px'; padding = '6px 14px'; fontSize = '13px' } } -Content {
                                                New-UDElement -Tag 'b' -Content { [string]$kindCount }
                                                " $($kindStyle[$kind].Word)"
                                            }
                                        }
                                    }
                                }
                                $savedText = try { " (saved $(([datetime]$review.LatestSavedAt).ToString('yyyy-MM-dd HH:mm')))" } catch { '' }
                                $changeHead = @{ style = @{ textAlign = 'left'; padding = '6px 10px'; color = '#64748b'; fontWeight = '600'; fontSize = '12px'; borderBottom = '1px solid #e5e7eb' } }
                                if ($changeDetails.Count -gt 0) {
                                    New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px'; marginBottom = '8px' } } -Content {
                                        New-UDElement -Tag 'thead' -Content {
                                            New-UDElement -Tag 'tr' -Content {
                                                foreach ($header in 'Setting', "Version $($review.LatestVersion)$savedText", 'This draft', 'From') {
                                                    New-UDElement -Tag 'th' -Attributes $changeHead -Content { $header }
                                                }
                                            }
                                        }
                                        New-UDElement -Tag 'tbody' -Content {
                                            foreach ($change in $changeDetails) {
                                                $changeCell = { param ($Width) @{ style = @{ width = $Width; padding = '6px 10px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top'; wordBreak = 'break-word'; backgroundColor = $kindStyle[$change.Kind].Cell } } }
                                                New-UDElement -Tag 'tr' -Content {
                                                    New-UDElement -Tag 'td' -Attributes @{ style = @{ width = '26%'; padding = '6px 10px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top' } } -Content {
                                                        New-UDElement -Tag 'div' -Content { $change.Label }
                                                        if ($change.Note) {
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ fontSize = '12px'; color = '#6b7280' } } -Content { $change.Note }
                                                        }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes (& $changeCell '26%') -Content {
                                                        if ($change.Before) { $change.Before } else { New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#9ca3af' } } -Content { 'none' } }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes (& $changeCell '26%') -Content {
                                                        if ($change.After) { New-UDElement -Tag 'b' -Content { $change.After } } else { New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#9ca3af' } } -Content { 'removed' } }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '6px 10px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top' } } -Content {
                                                        if ($change.From) {
                                                            $fromStyle = switch ($change.From) {
                                                                'Definition' { @{ backgroundColor = '#eef0f3'; color = '#374151' } }
                                                                'Baseline' { @{ backgroundColor = '#fef3c7'; color = '#92400e' } }
                                                                default { @{ backgroundColor = '#e8eef6'; color = '#1f3a5f' } }
                                                            }
                                                            New-UDElement -Tag 'span' -Attributes @{ style = $fromStyle + @{ borderRadius = '10px'; padding = '2px 9px'; fontSize = '12px'; whiteSpace = 'nowrap' } } -Content { $change.From }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                if ($quietDetails.Count -gt 0) {
                                    $kindWord = @{ Removed = 'removed'; Added = 'stored'; Changed = 'changed' }
                                    $quietSentences = @(
                                        foreach ($group in @($quietDetails | Where-Object -Property NoEffect -EQ 'OwnValue' | Group-Object -Property Winner, Kind)) {
                                            $groupWinner = $group.Group[0].Winner
                                            $groupKind = $group.Group[0].Kind
                                            $groupNames = [string[]]@($group.Group.Label)
                                            if ($groupNames.Count -eq 1) {
                                                "The own value of $($groupNames[0]) was $($kindWord[$groupKind]), because $groupWinner sets it."
                                            }
                                            else {
                                                "The own values of $(& $joinNames $groupNames) were $($kindWord[$groupKind]), because $groupWinner sets them."
                                            }
                                        }
                                        foreach ($quietDetail in @($quietDetails | Where-Object -Property NoEffect -EQ 'LaterProfile')) {
                                            "$($quietDetail.From) changed $($quietDetail.Label), but $($quietDetail.Winner) sets the value that applies."
                                        }
                                    )
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = '#f8fafc'; border = '1px solid #e5e7eb'; borderRadius = '6px'; padding = '8px 12px'; marginBottom = '8px'; fontSize = '13px'; color = '#4b5563' } } -Content {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = '600'; marginBottom = '2px' } } -Content { 'Also cleaned up, no effect on the server' }
                                        foreach ($quietSentence in $quietSentences) {
                                            New-UDElement -Tag 'div' -Content { $quietSentence }
                                        }
                                    }
                                }
                            }

                            # Plan P46, mockup 4: what the owner teams in Handoff or Verify provide, above the settings (owner, 2026-12-25).
                            # WP15 (mockup 7-3): the status of each stored request and what the next package changes.
                            $requestRows = @($review.RequestStatus)
                            if ($requestRows.Count -gt 0) {
                                $requestTeams = @($requestRows.Team | Sort-Object -Unique)
                                & $sectionTitle 'Requests for owner teams'
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e5e7eb'; borderRadius = '6px'; overflow = 'hidden'; backgroundColor = '#ffffff'; marginBottom = '8px' } } -Content {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; justifyContent = 'space-between'; backgroundColor = '#fff7e6'; borderBottom = '1px solid #e5e7eb'; padding = '6px 12px' } } -Content {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = '600' } } -Content { "$(@($requestRows | Where-Object -Property Change -NE 'Dropped').Count) request(s) for $($requestTeams -join ', ')$(if ($review.LatestVersion -gt 0) { " · version $($review.LatestVersion) saved" })" }
                                        if ($review.RequestsMarkdown) {
                                            New-UDButton -Text 'Preview requests.md' -Variant 'text' -Size 'small' -OnClick {
                                                $requestsMarkdown = (Get-SqlWizardAppReview -DefinitionId $DefinitionId).RequestsMarkdown
                                                Show-UDModal -Header { New-UDTypography -Text 'prerequisites/requests.md' -Variant 'h6' } -Content {
                                                    Show-SqlWizardAppRequestPreview -Markdown $requestsMarkdown
                                                } -Footer {
                                                    New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                                } -FullWidth -MaxWidth 'lg'
                                            }
                                        }
                                    }
                                    # WP16 slice 3 (P23, mockup 8-4): the channel, the last direct check, and Re-run verification.
                                    $verification = $null
                                    try {
                                        $verification = Get-SqlWizardAppVerification -DefinitionId $DefinitionId
                                    }
                                    catch {
                                        $verification = $null
                                    }
                                    if ($verification -and $verification.HasVersion) {
                                        $channelText = if ($verification.Channel -ceq 'Direct') {
                                            "Direct channel$(if ($verification.ProfileName) { " ($($verification.ProfileName))" })$(if ($verification.LastRunAt) { " $([char]0x00B7) last check $($verification.LastRunAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm')) by $($verification.LastRunBy)" }) $([char]0x00B7) next $($verification.NextRunAt.ToLocalTime().ToString('HH:mm'))"
                                        }
                                        else {
                                            "Manual upload$(if ($verification.ProfileName) { " ($($verification.ProfileName))" }) $([char]0x00B7) the run host's signed result of -CheckOnly verifies the requests"
                                        }
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; justifyContent = 'space-between'; borderBottom = '1px solid #e5e7eb'; padding = '4px 12px'; fontSize = '13px'; color = '#475569' } } -Content {
                                            New-UDElement -Tag 'div' -Content {
                                                $channelText
                                                if ($verification.Channel -ceq 'Direct' -and $verification.LastRunError) {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#b91c1c' } } -Content { "Last check: $($verification.LastRunError)" }
                                                }
                                            }
                                            New-UDButton -Text 'Re-run verification' -Icon (New-UDIcon -Icon 'Sync') -Variant 'text' -Size 'small' -OnClick {
                                                try {
                                                    $rerun = Invoke-SqlWizardAppVerification -DefinitionId $DefinitionId
                                                    if ($rerun.Channel -ceq 'Direct') {
                                                        $toast = "Direct check: $($rerun.Checked) request(s) checked, $($rerun.Changed) changed.$(if ($rerun.Errors.Count -gt 0) { ' ' + ($rerun.Errors -join ' ') })"
                                                        Show-UDToast -Message $toast -Duration $(if ($rerun.Errors.Count -gt 0) { 15000 } else { 6000 })
                                                        Sync-UDElement -Id 'wizardBody'
                                                    }
                                                    else {
                                                        Show-UDModal -Header { New-UDTypography -Text 'Re-run verification: Manual upload' -Variant 'h6' } -Content {
                                                            New-UDTypography -Text 'PSU cannot reach this environment. On the run host, in the extracted package, as the account that runs it:' -Variant 'body2'
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ fontFamily = 'Consolas, monospace'; backgroundColor = '#0f172a'; color = '#e2e8f0'; borderRadius = '4px'; padding = '8px 10px'; marginTop = '8px' } } -Content { '.\Install-SqlServer.ps1 -CheckOnly' }
                                                            New-UDTypography -Text 'Then upload the file it names below results\ under Customer > Requests > Upload result within 24 hours.' -Variant 'body2' -Sx @{ marginTop = '8px' }
                                                        } -Footer {
                                                            New-UDButton -Text 'Open Requests' -Variant 'outlined' -OnClick { Hide-UDModal; Invoke-UDRedirect -Url '/requests' }
                                                            New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                                        } -FullWidth -MaxWidth 'sm'
                                                    }
                                                }
                                                catch {
                                                    Show-UDToast -Message "The verification did not run: $($_.Exception.Message)" -Duration 12000
                                                }
                                            }
                                        }
                                    }
                                    $requestHead = @{ style = @{ textAlign = 'left'; padding = '6px 12px'; color = '#64748b'; fontWeight = '600'; fontSize = '12px'; borderBottom = '1px solid #f1f5f9' } }
                                    $requestCell = @{ style = @{ padding = '6px 12px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top' } }
                                    $requestChip = {
                                        param ([string]$Label, [string]$Tone)
                                        $tones = @{
                                            blue  = @{ backgroundColor = '#eef6ff'; color = '#1d4ed8'; border = '1px solid #a9c5f5' }
                                            amber = @{ backgroundColor = '#fff7e6'; color = '#92400e'; border = '1px solid #f5c97a' }
                                            green = @{ backgroundColor = '#ecfdf3'; color = '#166534'; border = '1px solid #9fdcb5' }
                                            red   = @{ backgroundColor = '#fdecec'; color = '#b91c1c'; border = '1px solid #f3b4b4' }
                                            gray  = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
                                        }
                                        New-UDChip -Label $Label -Size 'small' -Style ($tones[$Tone] + @{ marginRight = '6px'; height = '20px' })
                                    }
                                    $statusTone = @{ Created = 'blue'; Sent = 'blue'; Checking = 'blue'; CheckFailed = 'red'; Attested = 'amber'; Verified = 'green'; Cancelled = 'gray' }
                                    New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px' } } -Content {
                                        New-UDElement -Tag 'thead' -Content {
                                            New-UDElement -Tag 'tr' -Content {
                                                foreach ($header in 'Team', 'Request', 'Status', 'This draft', 'From') {
                                                    New-UDElement -Tag 'th' -Attributes $requestHead -Content { $header }
                                                }
                                            }
                                        }
                                        New-UDElement -Tag 'tbody' -Content {
                                            foreach ($requestRow in $requestRows) {
                                                New-UDElement -Tag 'tr' -Content {
                                                    New-UDElement -Tag 'td' -Attributes $requestCell -Content {
                                                        New-UDElement -Tag 'b' -Content { $requestRow.Team }
                                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#64748b'; fontSize = '12px' } } -Content { $requestRow.Mode }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes $requestCell -Content {
                                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ fontWeight = '600'; textDecoration = $(if ($requestRow.Change -eq 'Dropped') { 'line-through' } else { 'none' }) } } -Content { $requestRow.Title }
                                                        if (@($requestRow.Details).Count -gt 0) {
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#475569'; fontSize = '13px' } } -Content { @($requestRow.Details) -join ' · ' }
                                                        }
                                                        if ($requestRow.Change -eq 'Replaced' -and $requestRow.Previous) {
                                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#b91c1c'; fontSize = '12px'; textDecoration = 'line-through' } } -Content { "$($requestRow.Previous.Title): $(@($requestRow.Previous.Details) -join ' · ')" }
                                                        }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes $requestCell -Content {
                                                        if ($requestRow.Status) {
                                                            & $requestChip $requestRow.Status $statusTone[$requestRow.Status]
                                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ fontSize = '13px'; color = '#475569' } } -Content {
                                                                @(
                                                                    "version $($requestRow.Version)"
                                                                    if ($requestRow.StatusBy -and $requestRow.Status -cin 'Attested', 'Verified', 'CheckFailed') { "by $($requestRow.StatusBy)" }
                                                                    if ($requestRow.StatusAt) { $requestRow.StatusAt.ToLocalTime().ToString('yyyy-MM-dd HH:mm') }
                                                                ) -join ', '
                                                            }
                                                        }
                                                        else {
                                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#94a3b8' } } -Content { $(if ($requestRow.Change -eq 'Verify') { 'no request' } else { 'not sent yet' }) }
                                                        }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes $requestCell -Content {
                                                        switch ($requestRow.Change) {
                                                            'Unchanged' { New-UDElement -Tag 'span' -Content { 'unchanged: keeps its status' } }
                                                            'New' {
                                                                & $requestChip 'new' 'green'
                                                                New-UDElement -Tag 'span' -Attributes @{ style = @{ fontSize = '13px' } } -Content { 'the next package creates it' }
                                                            }
                                                            'Replaced' {
                                                                & $requestChip 'replaced' 'blue'
                                                                New-UDElement -Tag 'span' -Attributes @{ style = @{ fontSize = '13px' } } -Content { 'the next package cancels the old request and creates this one' }
                                                            }
                                                            'Dropped' {
                                                                & $requestChip 'dropped' 'gray'
                                                                New-UDElement -Tag 'span' -Attributes @{ style = @{ fontSize = '13px' } } -Content { 'the next package cancels it' }
                                                            }
                                                            default { New-UDElement -Tag 'span' -Attributes @{ style = @{ fontSize = '13px' } } -Content { 'Verify: the run checks it' } }
                                                        }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes $requestCell -Content { $(if ($requestRow.Change -eq 'Dropped') { '–' } elseif ($requestRow.Origin) { $requestRow.Origin } else { 'step 9' }) }
                                                }
                                            }
                                        }
                                    }
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ padding = '8px 12px'; fontSize = '13px'; color = '#475569' } } -Content { 'A request never blocks saving or generating; generating a package sends the requests, and the owner teams see them under Customer > Requests. The run stops before any change while one of them is missing (exit code 2); Install-SqlServer.ps1 -CheckOnly checks them without installing.' }
                                }
                            }

                            $nodeNames = @($review.Configurations | ForEach-Object -Process { [string]$_.ComputerName })
                            & $sectionTitle 'Settings by wizard step'
                            $settingsIntro = 'Your answers merged with the baseline and the profiles of the definition. The tag after a value names where it comes from.'
                            if ($nodeNames.Count -eq 1) {
                                $settingsIntro = "Settings for $($nodeNames[0]). $settingsIntro"
                            }
                            New-UDTypography -Text $settingsIntro -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 1 }
                            $originStyle = @{
                                Definition  = @{ backgroundColor = '#e0e7ff'; color = '#3730a3' }
                                Computed    = @{ backgroundColor = '#f3e8ff'; color = '#6b21a8' }
                                Default     = @{ backgroundColor = '#f3f4f6'; color = '#4b5563' }
                                Node        = @{ backgroundColor = '#e0f2fe'; color = '#075985' }
                                Baseline    = @{ backgroundColor = '#fef3c7'; color = '#92400e' }
                            }
                            $valueCell = {
                                param ([string]$Text, [string]$Origin, [int]$Span = 1)
                                # Any other origin names a profile, such as Environment Prod (plan P33).
                                $tagStyle = if ($originStyle.ContainsKey($Origin)) { $originStyle[$Origin] } else { $originStyle['Baseline'] }
                                New-UDElement -Tag 'td' -Attributes @{ colSpan = $Span; style = @{ padding = '6px 12px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top'; wordBreak = 'break-word' } } -Content {
                                    New-UDElement -Tag 'span' -Attributes @{ style = @{ marginRight = '8px' } } -Content { $Text }
                                    if ($Origin) {
                                        New-UDElement -Tag 'span' -Attributes @{ style = $tagStyle + @{ borderRadius = '10px'; padding = '1px 8px'; fontSize = '11px'; fontWeight = '600'; whiteSpace = 'nowrap' } } -Content { $Origin }
                                    }
                                }
                            }
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = 'repeat(auto-fill, minmax(max(420px, calc((100% - 48px) / 4)), 1fr))'; gap = '16px'; alignItems = 'stretch' } } -Content {
                                foreach ($section in $review.Sections) {
                                    $sectionStep = [int]$section.Step
                                    $sectionReady = @($wizardSteps | Where-Object -FilterScript { $_.Number -eq $sectionStep -and $_.Ready }).Count -gt 0
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e5e7eb'; borderRadius = '6px'; overflow = 'hidden'; backgroundColor = '#ffffff' } } -Content {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; justifyContent = 'space-between'; backgroundColor = '#f8fafc'; borderBottom = '1px solid #e5e7eb'; padding = '6px 12px' } } -Content {
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '10px'; fontWeight = '600' } } -Content {
                                                if ($sectionStep -lt 99) {
                                                    New-UDElement -Tag 'span' -Attributes @{ style = @{ display = 'inline-flex'; alignItems = 'center'; justifyContent = 'center'; width = '24px'; height = '24px'; borderRadius = '50%'; backgroundColor = '#1e3a5f'; color = '#ffffff'; fontSize = '12px' } } -Content { [string]$sectionStep }
                                                }
                                                New-UDElement -Tag 'span' -Content { $section.Title }
                                            }
                                            if ($sectionReady) {
                                                New-UDButton -Text 'Edit' -Variant 'text' -Size 'small' -OnClick {
                                                    $Session:SqlWizardStep[$DefinitionId] = $sectionStep
                                                    $Session:SqlWizardErrors[$DefinitionId] = @()
                                                    Sync-UDElement -Id 'wizardBody'
                                                }
                                            }
                                        }
                                        New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px' } } -Content {
                                            if ($nodeNames.Count -gt 1) {
                                                New-UDElement -Tag 'thead' -Content {
                                                    New-UDElement -Tag 'tr' -Content {
                                                        New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '6px 12px'; color = '#64748b'; fontWeight = '600'; fontSize = '12px' } } -Content { 'Setting' }
                                                        foreach ($nodeName in $nodeNames) {
                                                            New-UDElement -Tag 'th' -Attributes @{ style = @{ textAlign = 'left'; padding = '6px 12px'; color = '#64748b'; fontWeight = '600'; fontSize = '12px' } } -Content { $nodeName }
                                                        }
                                                    }
                                                }
                                            }
                                            New-UDElement -Tag 'tbody' -Content {
                                                foreach ($row in $section.Rows) {
                                                    New-UDElement -Tag 'tr' -Content {
                                                        New-UDElement -Tag 'td' -Attributes @{ style = @{ width = '38%'; padding = '6px 12px'; borderBottom = '1px solid #f1f5f9'; color = '#475569'; verticalAlign = 'top' } } -Content { $row.Label }
                                                        if ($row.Same) {
                                                            & $valueCell $row.Values[0] $row.Origins[0] ([Math]::Max(1, $nodeNames.Count))
                                                        }
                                                        else {
                                                            for ($index = 0; $index -lt $row.Values.Count; $index++) {
                                                                & $valueCell $row.Values[$index] $row.Origins[$index]
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                # Step 9 follows card 8 as a full-width card with the custom steps as a table (owner, 2026-12-23: option B).
                                $stepRows = @($review.CustomSteps)
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ gridColumn = '1 / -1'; border = '1px solid #e5e7eb'; borderRadius = '6px'; overflow = 'hidden'; backgroundColor = '#ffffff' } } -Content {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; justifyContent = 'space-between'; backgroundColor = '#f8fafc'; borderBottom = '1px solid #e5e7eb'; padding = '6px 12px' } } -Content {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '10px'; fontWeight = '600' } } -Content {
                                            New-UDElement -Tag 'span' -Attributes @{ style = @{ display = 'inline-flex'; alignItems = 'center'; justifyContent = 'center'; width = '24px'; height = '24px'; borderRadius = '50%'; backgroundColor = '#1e3a5f'; color = '#ffffff'; fontSize = '12px' } } -Content { '9' }
                                            New-UDElement -Tag 'span' -Content { 'Custom steps' }
                                        }
                                        New-UDButton -Text 'Edit' -Variant 'text' -Size 'small' -OnClick {
                                            $Session:SqlWizardStep[$DefinitionId] = 9
                                            $Session:SqlWizardErrors[$DefinitionId] = @()
                                            Sync-UDElement -Id 'wizardBody'
                                        }
                                    }
                                    if ($stepRows.Count -eq 0) {
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ padding = '8px 12px'; fontSize = '14px'; color = '#475569' } } -Content { 'No custom steps; the package runs the built-in steps only.' }
                                    }
                                    else {
                                        $stepHead = @{ style = @{ textAlign = 'left'; padding = '6px 12px'; color = '#64748b'; fontWeight = '600'; fontSize = '12px'; borderBottom = '1px solid #f1f5f9' } }
                                        $kindTag = @{
                                            Added   = @{ Text = 'added'; Border = '#93c5fd'; Color = '#1d4ed8' }
                                            Changed = @{ Text = 'changed'; Border = '#fcd34d'; Color = '#92400e' }
                                        }
                                        New-UDElement -Tag 'table' -Attributes @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px' } } -Content {
                                            New-UDElement -Tag 'thead' -Content {
                                                New-UDElement -Tag 'tr' -Content {
                                                    foreach ($header in 'Phase', 'Step', 'Version', 'Mode', 'Parameters', 'Owner team') {
                                                        New-UDElement -Tag 'th' -Attributes $stepHead -Content { $header }
                                                    }
                                                }
                                            }
                                            New-UDElement -Tag 'tbody' -Content {
                                                foreach ($stepRow in $stepRows) {
                                                    $removed = $stepRow.Kind -eq 'Removed'
                                                    $stepCell = @{ style = @{ padding = '6px 12px'; borderBottom = '1px solid #f1f5f9'; verticalAlign = 'top'; textDecoration = $(if ($removed) { 'line-through' } else { 'none' }); color = $(if ($removed) { '#991b1b' } else { '#111827' }) } }
                                                    New-UDElement -Tag 'tr' -Content {
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content { "$($stepRow.Phase) $($stepRow.Order)" }
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content {
                                                            New-UDElement -Tag 'b' -Content { $stepRow.Name }
                                                            if ($review.LatestVersion -gt 0 -and $kindTag.ContainsKey([string]$stepRow.Kind)) {
                                                                $tagStyle = $kindTag[[string]$stepRow.Kind]
                                                                New-UDElement -Tag 'span' -Attributes @{ style = @{ marginLeft = '8px'; border = "1px solid $($tagStyle.Border)"; color = $tagStyle.Color; borderRadius = '10px'; padding = '0 8px'; fontSize = '12px'; fontWeight = '400' } } -Content { $tagStyle.Text }
                                                            }
                                                        }
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content { $(if ($removed) { $stepRow.BeforeVersion } else { $stepRow.Version }) }
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content { $(if ($removed) { $stepRow.BeforeMode } else { $stepRow.Mode }) }
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content {
                                                            $parameterIndex = 0
                                                            foreach ($stepParameter in @($stepRow.Parameters)) {
                                                                if ($parameterIndex++ -gt 0) { ', ' }
                                                                "$($stepParameter.Name): "
                                                                $shownValue = if ($removed) { $stepParameter.Before } else { $stepParameter.Value }
                                                                if (-not $removed -and $stepParameter.Missing) {
                                                                    New-UDElement -Tag 'span' -Attributes @{ style = @{ color = '#b91c1c' } } -Content { 'empty' }
                                                                }
                                                                else {
                                                                    $(if ($shownValue) { $shownValue } else { 'default' })
                                                                }
                                                            }
                                                            if (@($stepRow.Parameters).Count -eq 0) { 'none' }
                                                        }
                                                        New-UDElement -Tag 'td' -Attributes $stepCell -Content { $(if ($stepRow.Mode -eq 'Handoff' -and -not $removed) { "$($stepRow.OwnerTeam) · request" } else { $stepRow.OwnerTeam }) }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            & $infoBox $(if ($review.Errors.Count -gt 0 -or $violations.Count -gt 0) { 'Errors and policy violations block saving and generating. Warnings are allowed.' } else { 'No blocking errors; warnings are allowed. Continue to Generate to save the version and build the package.' })
                        }
                        11 {
                            New-UDTypography -Text '11  Generate' -Variant 'h6' -GutterBottom
                            $review = Get-SqlWizardAppReview -DefinitionId $DefinitionId
                            $packages = @(Get-SqlWizardAppPackage -DefinitionId $DefinitionId -IncludeContent)
                            $latestVersion = $review.LatestVersion

                            & $sectionTitle 'Version'
                            if ($review.HasChanges -and $latestVersion -gt 0) {
                                New-UDTypography -Text "The draft differs from version $latestVersion. Save it as version $($latestVersion + 1) to package the changes." -Variant 'body2' -Sx @{ mb = 1 }
                            }
                            elseif ($latestVersion -gt 0) {
                                New-UDTypography -Text "Version $latestVersion is saved and matches the draft." -Variant 'body2' -Sx @{ mb = 1 }
                            }
                            else {
                                New-UDTypography -Text 'No version is saved yet.' -Variant 'body2' -Sx @{ mb = 1 }
                            }
                            if ($review.Errors.Count -gt 0) {
                                New-UDAlert -Severity 'warning' -Text "The draft has $($review.Errors.Count) error(s); fix them on step 10 before saving."
                            }
                            # Plan P46, mockup 4: the package carries the requests; the SQL team passes them on.
                            $handoffRequests = @($review.Requests | Where-Object -FilterScript { $_.Mode -ceq 'Handoff' })
                            if ($handoffRequests.Count -gt 0) {
                                $requestTeams = @($handoffRequests | Group-Object -Property Team | Sort-Object -Property Name)
                                $requestFiles = @('prerequisites/requests.md') + @($requestTeams | Where-Object -FilterScript { @($_.Group | Where-Object -FilterScript { $_.Script }).Count -gt 0 } | ForEach-Object -Process { "Request-$($_.Name -replace '[^A-Za-z0-9]', '').ps1" })
                                & $infoBox "The package holds $(@($requestTeams | ForEach-Object -Process { "$($_.Count) request(s) for the $($_.Name) team" }) -join ' and '): send $($requestFiles -join ' and ') to them, for example as a ticket. The run stops before any change until they are done; Install-SqlServer.ps1 -CheckOnly checks them without installing." '#fff7e6'
                            }
                            $violationCount = @($review.Violations).Count
                            if ($violationCount -gt 0) {
                                New-UDAlert -Severity 'error' -Text "The draft breaks $violationCount policy rule(s); step 10 lists them. Saving and generating stay blocked until they are fixed."
                            }
                            New-UDStack -Direction 'row' -Spacing 2 -Children {
                                if ($isAuthor -and $review.HasChanges) {
                                    New-UDButton -Text "Save as version $($latestVersion + 1)" -Variant 'contained' -Disabled:(-not $review.CanSave) -ShowLoading -OnClick {
                                        try {
                                            $saved = Save-SqlWizardAppVersion -DefinitionId $DefinitionId -Confirm:$false
                                            Show-UDToast -Message "Version $($saved.Version) saved."
                                        }
                                        catch {
                                            Show-UDToast -Message $_.Exception.Message -Duration 10000
                                        }
                                        Sync-UDElement -Id 'wizardBody'
                                    }
                                }
                                if ($isAuthor -and $latestVersion -gt 0) {
                                    $packaged = @($packages | Where-Object -FilterScript { $_.Version -eq $latestVersion -and $_.Exists }).Count -gt 0
                                    # Without changes the draft is the latest version, so its violations are the version's (plan P34).
                                    New-UDButton -Text $(if ($packaged) { "Generate package v$latestVersion again" } else { "Generate package v$latestVersion" }) -Variant $(if ($review.HasChanges) { 'outlined' } else { 'contained' }) -Disabled:(-not $review.HasChanges -and $violationCount -gt 0) -ShowLoading -OnClick {
                                        try {
                                            $package = New-SqlWizardAppPackage -DefinitionId $DefinitionId -Version $latestVersion -Confirm:$false
                                            Show-UDToast -Message "Package $(Split-Path -Path $package.FilePath -Leaf) is ready."
                                        }
                                        catch {
                                            $details = @($_.Exception.Data['ValidationErrors'] | Where-Object -FilterScript { $_ } | ForEach-Object -Process { "step $($_.Step) $($_.Field): $($_.Message)" }) -join ' '
                                            if ($_.Exception.Data['PolicyViolations']) {
                                                # The message already names the first violations.
                                                $details = ''
                                            }
                                            Show-UDToast -Message "$($_.Exception.Message) $details" -Duration 15000
                                        }
                                        Sync-UDElement -Id 'wizardBody'
                                    }
                                }
                            }

                            & $sectionTitle 'Packages'
                            if ($packages.Count -eq 0) {
                                New-UDTypography -Text 'No package is generated yet.' -Variant 'body2'
                            }
                            else {
                                New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                    New-UDElement -Tag 'thead' -Content {
                                        New-UDElement -Tag 'tr' -Content {
                                            foreach ($header in 'Version', 'File', 'SHA-256', 'Generated', 'By', '') {
                                                New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                            }
                                        }
                                    }
                                    New-UDElement -Tag 'tbody' -Content {
                                        foreach ($package in $packages) {
                                            $packageId = $package.Id
                                            $generated = ([datetime]::Parse($package.CreatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC'
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { "v$($package.Version)" }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { [string]$package.FileName }
                                                New-UDElement -Tag 'td' -Attributes @{ style = @{ padding = '4px 8px'; borderBottom = '1px solid #e5e7eb'; fontFamily = 'Consolas, monospace'; fontSize = '13px' } } -Content { ([string]$package.ContentHash).Substring(0, [Math]::Min(12, ([string]$package.ContentHash).Length)) + '...' }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $generated }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { [string]$package.CreatedBy }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    if ($package.Exists) {
                                                        New-UDButton -Text 'Download (.zip)' -Variant 'outlined' -Size 'small' -OnClick {
                                                            # Looked up again on click, so the download follows the user's current access.
                                                            $download = Get-SqlWizardAppPackage -DefinitionId $DefinitionId | Where-Object -FilterScript { $_.Id -eq $packageId -and $_.Exists } | Select-Object -First 1
                                                            if ($download) {
                                                                Start-UDDownload -Path $download.FilePath -FileName $download.FileName -ContentType 'application/zip'
                                                            }
                                                            else {
                                                                Show-UDToast -Message 'The package file is no longer available.'
                                                            }
                                                        }
                                                    }
                                                    else {
                                                        'file missing'
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                $newest = $packages[0]
                                & $sectionTitle "Package contents (v$($newest.Version))"
                                $packageFiles = @($newest.Files | ForEach-Object -Process { ([string]$_) -replace '\\', '/' })
                                $stepNames = @($packageFiles | Where-Object -FilterScript { $_ -like 'Steps/*/*' } | ForEach-Object -Process { ($_ -split '/')[1] } | Sort-Object -Unique)
                                $nodeFiles = @($packageFiles | Where-Object -FilterScript { $_ -like 'Nodes/*' } | ForEach-Object -Process { [System.IO.Path]::GetFileNameWithoutExtension($_) })
                                $testFiles = @($packageFiles | Where-Object -FilterScript { $_ -like 'Tests/*' } | ForEach-Object -Process { ($_ -split '/')[-1] })
                                $contentRows = @(
                                    [pscustomobject]@{ Part = 'Install-SqlServer.ps1'; Text = 'Start script; run it on the run host' }
                                    [pscustomobject]@{ Part = 'Definition.psd1'; Text = "Answers of version $($newest.Version)" }
                                    [pscustomobject]@{ Part = 'Nodes'; Text = $(if ($nodeFiles.Count) { $nodeFiles -join ', ' } else { 'none' }) }
                                    [pscustomobject]@{ Part = "Steps ($($stepNames.Count))"; Text = $stepNames -join ', ' }
                                    [pscustomobject]@{ Part = 'Tests'; Text = $(if ($testFiles.Count) { $testFiles -join ', ' } else { 'none' }) }
                                )
                                New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                    New-UDElement -Tag 'tbody' -Content {
                                        foreach ($contentRow in $contentRows) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes @{ style = $cellStyle.style + @{ width = '220px'; fontWeight = '600' } } -Content { $contentRow.Part }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $contentRow.Text }
                                            }
                                        }
                                    }
                                }
                                New-UDTypography -Text "$($packageFiles.Count) files, SHA-256 $($newest.ContentHash), generator $($newest.GeneratorVersion). Every package passed validation of the node settings, a parse check of all scripts, and the secret scan; Generate writes nothing when one of them fails." -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; wordBreak = 'break-all' }
                            }
                        }
                    }
                }
            }

            # Right: the information panel of steps 1 and 5
            if ($hasSidePanel) {
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                    switch ($current) {
                        1 {
                            New-UDCard -Content {
                                New-UDTypography -Text 'Profile layers applied' -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '8px' }
                                $appliedLayers = @(
                                    @{ Name = 'Global baseline'; Note = 'company standards' }
                                    foreach ($chosenProfile in @($state.Layers.Profiles)) {
                                        @{ Name = $chosenProfile.ProfileName; Note = "profile of the layer $($chosenProfile.LayerName)" }
                                    }
                                    @{ Name = $state.Definition.Name; Note = 'this definition' }
                                )
                                foreach ($layer in $appliedLayers) {
                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = '#f9fafb'; border = '1px solid #e5e7eb'; borderRadius = '4px'; padding = '8px 12px'; marginBottom = '8px' } } -Content {
                                        New-UDTypography -Text $layer.Name -Variant 'body2' -Style @{ fontWeight = '600' }
                                        New-UDTypography -Text $layer.Note -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                    }
                                }
                                & $infoBox 'Reachability is a hint only; nothing is changed on the nodes. Look up needs read access over WinRM for the PSU service account; otherwise enter the facts by hand.'
                            }
                        }
                        5 {
                            New-UDCard -Content {
                                New-UDTypography -Text 'Volume check per node' -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '8px' }
                                if ($volumeLetters.Count -eq 0) {
                                    & $infoBox 'Enter the paths first: the table gets one column per drive they use.'
                                }
                                elseif ($nodes.Count -eq 0) {
                                    & $infoBox 'Add the nodes on step 1 first.'
                                }
                                else {
                                    New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                        New-UDElement -Tag 'thead' -Content {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'th' -Attributes $headStyle -Content { 'Node' }
                                                foreach ($letter in $volumeLetters) {
                                                    New-UDElement -Tag 'th' -Attributes $headStyle -Content { "$($letter): GB" }
                                                }
                                                New-UDElement -Tag 'th' -Attributes $headStyle -Content { '' }
                                            }
                                        }
                                        New-UDElement -Tag 'tbody' -Content {
                                            for ($index = 0; $index -lt $nodes.Count; $index++) {
                                                $node = $nodes[$index]
                                                $nodeIndex = $index
                                                New-UDElement -Tag 'tr' -Content {
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $node['ComputerName'] }
                                                    foreach ($letter in $volumeLetters) {
                                                        $volume = @($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ -and ([string]$_['Letter']).ToUpperInvariant() -eq $letter }) | Select-Object -First 1
                                                        New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                            New-UDTextbox -Id "wizard-volume-$nodeIndex-$letter" -OnBlur $recheckOnBlur -Value $(if ($volume -and $null -ne $volume['SizeGB']) { [string]$volume['SizeGB'] }) -Placeholder '-' -Disabled:(-not $isAuthor)
                                                        }
                                                    }
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                        if ($isAuthor) {
                                                            New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                                                try {
                                                                    $facts = Get-SqlWizardAppNodeFact -ComputerName $node['ComputerName'] -Domain $answers['domain']
                                                                    $missing = foreach ($letter in $volumeLetters) {
                                                                        $found = @($facts.Volumes | Where-Object -FilterScript { $_.Letter -eq $letter }) | Select-Object -First 1
                                                                        if ($found) {
                                                                            Set-UDElement -Id "wizard-volume-$nodeIndex-$letter" -Properties @{ value = [string]$found.SizeGB }
                                                                        }
                                                                        else {
                                                                            "$($letter):"
                                                                        }
                                                                    }
                                                                    $allocation = @($facts.Volumes | Where-Object -FilterScript { $_.Letter -in $volumeLetters -and $_.AllocationUnitKB } | ForEach-Object -Process { "$($_.Letter): $($_.AllocationUnitKB) KB" }) -join ', '
                                                                    $message = if ($missing) { "$($node['ComputerName']) has no drive $($missing -join ', ')." } else { "Read the volumes of $($node['ComputerName'])." }
                                                                    if ($allocation) {
                                                                        $message += " Allocation unit: $allocation."
                                                                    }
                                                                    Show-UDToast -Message "$message Save the draft to keep the sizes."
                                                                }
                                                                catch {
                                                                    Show-UDToast -Message $_.Exception.Message -Duration 10000
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    New-UDTypography -Text 'Sizes in GB, typed or read with Look up; nothing is changed on the nodes.' -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                }
                            }
                        }
                    }
                }
            }
        }

        # Footer: navigation
        New-UDCard -Content {
            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                $previous = @($wizardSteps | Where-Object -FilterScript { $_.Ready -and $_.Number -lt $current } | Select-Object -Last 1).Number
                New-UDButton -Text 'Back' -Variant 'outlined' -Disabled:(-not $previous) -OnClick {
                    if ($savesInput) {
                        $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -CurrentStep $previous -Confirm:$false
                    }
                    $Session:SqlWizardStep[$DefinitionId] = $previous
                    $Session:SqlWizardErrors[$DefinitionId] = @()
                    Sync-UDElement -Id 'wizardBody'
                }

                $savedText = if ($state.Source -eq 'Draft' -and $state.UpdatedAt) { 'Draft saved ' + ([datetime]::Parse($state.UpdatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC' } else { '' }
                New-UDTypography -Text $savedText -Variant 'body2' -Sx @{ color = 'text.secondary' }

                New-UDStack -Direction 'row' -Spacing 2 -Children {
                    if ($savesInput) {
                        New-UDButton -Text 'Save draft' -Variant 'outlined' -OnClick {
                            $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -CurrentStep $current -Confirm:$false
                            $Session:SqlWizardErrors[$DefinitionId] = @($result.Errors)
                            Show-UDToast -Message $(if ($result.Valid) { 'Draft saved.' } else { "Draft saved; step $current has $(@($result.Errors).Count) problem(s) to fix." })
                            Sync-UDElement -Id 'wizardBody'
                        }
                    }
                    $next = @($wizardSteps | Where-Object -FilterScript { $_.Number -gt $current -and $_.Ready } | Select-Object -First 1).Number
                    if ($current -ge $lastReadyStep) {
                        $finishCustomerId = $state.Definition.CustomerId
                        New-UDButton -Text 'Finish' -Variant 'contained' -OnClick {
                            Invoke-UDRedirect -Url "/definitions/$finishCustomerId"
                        }
                    }
                    else {
                        New-UDButton -Text 'Next' -Variant 'contained' -OnClick {
                            if (-not $savesInput) {
                                $Session:SqlWizardStep[$DefinitionId] = $next
                                $Session:SqlWizardErrors[$DefinitionId] = @()
                                Sync-UDElement -Id 'wizardBody'
                                return
                            }

                            $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters -ProfileLayerId $profileLayerIds -CustomStep $customStepFields) -NextStep $next -Confirm:$false
                            if ($result.Valid) {
                                $Session:SqlWizardStep[$DefinitionId] = $next
                                $Session:SqlWizardErrors[$DefinitionId] = @()
                            }
                            else {
                                $Session:SqlWizardErrors[$DefinitionId] = @($result.Errors)
                            }
                            Sync-UDElement -Id 'wizardBody'
                        }
                    }
                }
            }
        }
    }
}
