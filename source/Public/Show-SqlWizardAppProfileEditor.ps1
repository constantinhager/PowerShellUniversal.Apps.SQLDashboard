function Show-SqlWizardAppProfileEditor {
    <#
    .SYNOPSIS
        Draws the settings editor of one profile on a page of the app.

    .DESCRIPTION
        Draws a header card with the profile's path, name, and the number of
        settings it sets, then one card per wizard step with a row for each
        setting: the label, the input, the value of the baseline, and a
        one-line explanation (phase 2 plan P16, P33). An empty field leaves
        the setting to the other layers; a yes-or-no setting offers Yes, No,
        and Inherit; a list of fixed choices offers (none) to set an empty
        list. Next to a value sits the Locked switch, which keeps the value
        the profile sets; while it is on, a box beside it takes the reason of
        the lock. Every other rule is its own box with Remove
        (Show-SqlWizardAppPolicyRule), and + Rule adds one
        (Show-SqlWizardAppPolicyRuleAdder). Step 8 ends with the computed memory left for Windows,
        which takes only a minimum (plan P34). Save reads every field with
        Get-SqlWizardAppProfileEditorInput and every rule with
        Get-SqlWizardAppProfileEditorPolicy and writes them in one step with
        Set-SqlWizardAppProfileSetting -Values -Policy, which checks the
        values as the wizard does and the rules with Test-SqlWizardPolicyRule. A caller who may not edit sees the
        fields disabled and no Save button. The function exists so that the
        click handlers, which PowerShell Universal runs in another runspace,
        can reach it as a module command.

    .PARAMETER Editor
        The profile as Get-SqlWizardAppProfileEditor returns it.

    .PARAMETER BackUrl
        The page Cancel and a successful Save return to, such as /profiles.
        Without it there is no Cancel button and Save stays on the page.

    .PARAMETER RefreshId
        The ID of the dynamic element to refresh after a save that stays on
        the page, so the header shows the new number of settings.

    .EXAMPLE
        Show-SqlWizardAppProfileEditor -Editor (Get-SqlWizardAppProfileEditor -Kind Profile -Id $profileId) -BackUrl '/profiles'

        Draws the editor of a profile with Cancel and Save.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'BackUrl', Justification = 'Read in the click handlers, which PowerShell Universal runs later.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'RefreshId', Justification = 'Read in the click handler, which PowerShell Universal runs later.')]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.ProfileEditor')]
        [System.Management.Automation.PSObject]
        $Editor,

        [Parameter()]
        [string]
        $BackUrl,

        [Parameter()]
        [string]
        $RefreshId
    )

    $editorKind = $Editor.Kind
    $editorId = $Editor.Id
    $editorName = $Editor.Name
    $canEdit = [bool]$Editor.CanEdit
    $fields = @($Editor.Fields)
    $ownerTeams = @($Editor.OwnerTeams | Where-Object -FilterScript { $_ })
    $executionModes = if ($Editor.ExecutionModes -is [System.Collections.IDictionary]) { $Editor.ExecutionModes } else { @{} }
    $kindLabel = if ($editorKind -eq 'Baseline') { 'Baseline profile' } else { "Layer $($Editor.LayerName)" }
    $introduction = if ($editorKind -eq 'Baseline') {
        "The defaults of the whole service, for every customer. The customers' profiles override them, and an install definition overrides them all."
    }
    else {
        'Set only what this profile decides; an empty field leaves the setting to the baseline, shown below the field, or to the other profiles a definition chooses. A later layer wins over an earlier one, and the definition over all of them.'
    }
    $editorTitle = if ($editorKind -eq 'Baseline') { 'Baseline profile' } else { "Settings of $editorName" }

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text $Editor.Path -Variant 'caption' -Sx @{ color = 'text.secondary' }
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDTypography -Text $editorTitle -Variant 'h5'
                    New-UDChip -Label $kindLabel -Size 'small' -Variant 'outlined'
                    New-UDChip -Label "$($Editor.SetCount) of $(@($fields | Where-Object -Property Kind -NE 'Computed').Count) set" -Size 'small' -Color 'primary' -Variant 'outlined'
                    if ($Editor.RuleCount -gt 0) {
                        New-UDChip -Label "$($Editor.RuleCount) rule(s)" -Size 'small' -Variant 'outlined' -Icon (New-UDIcon -Icon 'Lock')
                    }
                    if (-not $canEdit) {
                        New-UDChip -Label 'View only' -Size 'small' -Variant 'outlined'
                    }
                }
                New-UDTypography -Text $introduction -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            New-UDStack -Direction 'row' -Spacing 1 -Children {
                if ($BackUrl) {
                    New-UDButton -Text $(if ($canEdit) { 'Cancel' } else { 'Back' }) -Variant 'outlined' -OnClick { Invoke-UDRedirect -Url $BackUrl }
                }
                if ($canEdit) {
                    New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                        try {
                            $values = Get-SqlWizardAppProfileEditorInput
                            $policy = @(Get-SqlWizardAppProfileEditorPolicy)
                            $write = @{ Kind = $editorKind; Id = $editorId; Values = $values; Policy = $policy }
                            if ($editorKind -eq 'Profile') {
                                $write['ExecutionMode'] = Get-SqlWizardAppProfileEditorMode -Team $ownerTeams
                                $channelElement = Get-UDElement -Id 'profileChannel'
                                $channelValue = if ($channelElement -is [System.Collections.IDictionary]) { [string]$channelElement['value'] } elseif ($channelElement) { [string]$channelElement.value } else { '' }
                                $write['VerificationChannel'] = if ($channelValue -in 'Manual', 'Direct') { $channelValue } else { '' }
                            }
                            $null = Set-SqlWizardAppProfileSetting @write -Confirm:$false
                            Show-UDToast -Message "Saved the settings of $editorName."
                            if ($BackUrl) {
                                Invoke-UDRedirect -Url $BackUrl
                            }
                            elseif ($RefreshId) {
                                Sync-UDElement -Id $RefreshId
                            }
                        }
                        catch {
                            Show-UDToast -Message "The settings were not saved: $($_.Exception.Message)" -Duration 15000
                        }
                    }
                }
            }
        }
    }

    foreach ($step in $fields | Group-Object -Property Step | Sort-Object -Property { [int]$_.Name }) {
        $stepFields = @($step.Group)
        New-UDCard -Content {
            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                New-UDChip -Label $step.Name -Size 'small' -Color 'primary'
                New-UDTypography -Text $stepFields[0].StepTitle -Variant 'h6'
            }
            foreach ($field in $stepFields) {
                $fieldId = "profileSetting-$($field.Name)"
                $value = $field.Value
                New-UDGrid -Container -Spacing 2 -AlignItems 'flex-start' -Style @{ marginTop = '4px'; paddingTop = '8px'; borderTop = '1px solid #eef0f3' } -Children {
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 3 -Children {
                        New-UDTypography -Text $field.Label -Variant 'subtitle2' -Sx @{ paddingTop = '8px' }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                        switch ($field.Kind) {
                            'Computed' {
                                New-UDTypography -Text 'Computed per node' -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                            }
                            'Boolean' {
                                $selected = if (-not $field.IsSet) { 'Inherit' } elseif ([bool]$value) { 'Yes' } else { 'No' }
                                New-UDRadioGroup -Id $fieldId -Value $selected -Disabled:(-not $canEdit) -Sx @{ flexDirection = 'row' } -Children {
                                    New-UDRadio -Label 'Yes' -Value 'Yes'
                                    New-UDRadio -Label 'No' -Value 'No'
                                    New-UDRadio -Label 'Inherit' -Value 'Inherit'
                                }
                            }
                            'Choice' {
                                $choices = @($field.Choices)
                                New-UDSelect -Id $fieldId -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -DefaultValue $(if ($field.IsSet) { [string]$value } else { 'inherit' }) -Option {
                                    New-UDSelectOption -Name '(inherit)' -Value 'inherit'
                                    foreach ($choice in $choices) {
                                        New-UDSelectOption -Name $choice -Value $choice
                                    }
                                }
                            }
                            'ChoiceList' {
                                $choices = @($field.Choices)
                                $chosen = if ($field.IsSet -and @($value).Count -eq 0) { @('(none)') } else { @($value | Where-Object -FilterScript { $_ }) }
                                New-UDSelect -Id $fieldId -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Variant 'outlined' -FullWidth -Multiple -Checkbox -Disabled:(-not $canEdit) -DefaultValue $chosen -Option {
                                    foreach ($choice in $choices) {
                                        New-UDSelectOption -Name $choice -Value $choice
                                    }
                                    New-UDSelectOption -Name '(none)' -Value '(none)'
                                }
                            }
                            'List' {
                                New-UDTextbox -Id $fieldId -Variant 'outlined' -Multiline -Rows 2 -FullWidth -Disabled:(-not $canEdit) -Placeholder 'inherited' -Value (@($value | Where-Object -FilterScript { $_ }) -join "`n")
                            }
                            'Account' {
                                $account = if ($value -is [System.Collections.IDictionary]) { $value } else { @{} }
                                $accountType = if ($account['type']) { [string]$account['type'] } else { 'inherit' }
                                $accountName = [string]$account['name']
                                $accountSecret = [string]$account['secretName']
                                $accountFieldId = $fieldId
                                New-UDSelect -Id "$fieldId-type" -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -DefaultValue $accountType -Option {
                                    New-UDSelectOption -Name '(inherit)' -Value 'inherit'
                                    New-UDSelectOption -Name 'gMSA' -Value 'Gmsa'
                                    New-UDSelectOption -Name 'Domain user, password from a secret' -Value 'DomainUser'
                                    New-UDSelectOption -Name 'Virtual account (standalone only)' -Value 'Virtual'
                                } -OnChange {
                                    # Show only the fields the chosen type uses; keep what was typed so far.
                                    $chosenType = [string]$EventData
                                    $typedName = try { (Get-UDElement -Id "$accountFieldId-name").value } catch { $null }
                                    $typedSecret = try { (Get-UDElement -Id "$accountFieldId-secretName").value } catch { $null }
                                    if ($null -eq $typedName) { $typedName = $accountName }
                                    if ($null -eq $typedSecret) { $typedSecret = $accountSecret }
                                    Set-UDElement -Id "$accountFieldId-fields" -Content {
                                        if ($chosenType -in 'Gmsa', 'DomainUser') {
                                            New-UDTextbox -Id "$accountFieldId-name" -Variant 'outlined' -FullWidth -Placeholder $(if ($chosenType -eq 'Gmsa') { 'gMSA: DOMAIN\name$' } else { 'Account: DOMAIN\name' }) -Value ([string]$typedName)
                                        }
                                        if ($chosenType -eq 'DomainUser') {
                                            New-UDTextbox -Id "$accountFieldId-secretName" -Variant 'outlined' -FullWidth -Placeholder 'Name of the password secret' -Value ([string]$typedSecret)
                                        }
                                    }
                                }
                                New-UDElement -Tag 'div' -Id "$fieldId-fields" -Attributes @{ style = @{ display = 'flex'; flexDirection = 'column'; gap = '8px'; marginTop = '8px' } } -Content {
                                    if ($accountType -in 'Gmsa', 'DomainUser') {
                                        New-UDTextbox -Id "$fieldId-name" -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -Placeholder $(if ($accountType -eq 'Gmsa') { 'gMSA: DOMAIN\name$' } else { 'Account: DOMAIN\name' }) -Value $accountName
                                    }
                                    if ($accountType -eq 'DomainUser') {
                                        New-UDTextbox -Id "$fieldId-secretName" -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -Placeholder 'Name of the password secret' -Value $accountSecret
                                    }
                                }
                            }
                            default {
                                if ($field.Name -eq 'collation') {
                                    # The same list as step 3 of the wizard; empty: inherited.
                                    New-UDAutocomplete -Id $fieldId -Variant 'outlined' -Options @(Get-SqlWizardAppCollation) -FullWidth -Disabled:(-not $canEdit) -Value $(if ($field.IsSet) { [string]$value } else { '' })
                                }
                                else {
                                    New-UDTextbox -Id $fieldId -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -Placeholder 'inherited' -Value $(if ($field.IsSet) { [string]$value } else { '' })
                                }
                            }
                        }
                        if ($field.Inherited) {
                            New-UDTypography -Text "$($field.InheritedFrom): $($field.Inherited)" -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '4px' }
                        }

                        # Rules of the setting (plan P34, mockups chosen 2026-12-20): Lock as a switch next to the value, with its reason
                        # beside it while it is on; every other rule as its own box with Remove; + Rule adds one.
                        $fieldRules = if ($field.Rules -is [System.Collections.IDictionary]) { $field.Rules } else { @{} }
                        $isLocked = $fieldRules.Contains('Lock')
                        $ruleField = $field
                        if ('Lock' -in @($field.PolicyTypes) -and ($canEdit -or $isLocked)) {
                            $lockReasonBoxId = "$fieldId-lock-reason-box"
                            $lockReasonId = "$fieldId-lock-reason"
                            $lockReason = if ($isLocked) { [string]$fieldRules['Lock']['reason'] } else { '' }
                            # Two columns: the switch as wide as it needs, the reason left-aligned in the rest of the row (owner, 2026-12-20).
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = 'max-content minmax(0, 1fr)'; alignItems = 'center'; columnGap = '12px'; marginTop = '6px' } } -Content {
                                New-UDSwitch -Id "$fieldId-lock" -Label 'Locked' -Size 'small' -Checked $isLocked -Disabled:(-not $canEdit) -OnChange {
                                    $lockOn = [string]$EventData -eq 'True'
                                    Set-UDElement -Id $lockReasonBoxId -Content {
                                        if ($lockOn) {
                                            New-UDTextbox -Id $lockReasonId -Variant 'outlined' -FullWidth -Placeholder 'Reason for the lock (optional)' -Value $lockReason
                                        }
                                    }
                                }
                                New-UDElement -Tag 'div' -Id $lockReasonBoxId -Attributes @{ style = @{ minWidth = '0' } } -Content {
                                    if ($isLocked) {
                                        New-UDTextbox -Id $lockReasonId -Variant 'outlined' -Disabled:(-not $canEdit) -FullWidth -Placeholder 'Reason for the lock (optional)' -Value $lockReason
                                    }
                                }
                            }
                        }
                        $ruleTypes = @($field.PolicyTypes | Where-Object -FilterScript { $_ -and $_ -ne 'Lock' })
                        foreach ($ruleType in $ruleTypes) {
                            New-UDElement -Tag 'div' -Id "$fieldId-rule-$ruleType-row" -Content {
                                if ($fieldRules.Contains($ruleType)) {
                                    Show-SqlWizardAppPolicyRule -Field $ruleField -Type $ruleType -Disabled:(-not $canEdit)
                                }
                            }
                        }
                        if ($ruleTypes.Count -gt 0 -and $canEdit) {
                            New-UDElement -Tag 'div' -Id "$fieldId-rule-add" -Content { Show-SqlWizardAppPolicyRuleAdder -Field $ruleField }
                        }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                        New-UDTypography -Text $field.Help -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                    }
                }
            }
        }
    }

    # Execution modes per owner team (phase 2 plan P43, mockup 2 of 2026-12-25): a customer's profile only.
    if ($editorKind -eq 'Profile') {
        $modeHelp = @{
            Execute = 'Execute: the package does it; the SQL deploy identity needs the rights, for example by delegation on the SQL OU.'
            Verify  = 'Verify: the run checks only and stops before any change when the state is missing; no request.'
            Handoff = 'Handoff: the package carries a request and a script for the team; the run checks only and stops before any change until the team has done it.'
        }
        New-UDCard -Content {
            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                New-UDChip -Label 'Teams' -Size 'small' -Color 'primary'
                New-UDTypography -Text 'Execution modes per owner team' -Variant 'h6'
            }
            New-UDTypography -Text 'How the package handles the steps of each team in definitions that use this profile. Not set leaves the team to the other profiles; without any, its steps run as Execute. A later layer wins.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '4px' }
            if ($ownerTeams.Count -eq 0) {
                New-UDTypography -Text 'This customer has no owner teams yet: every step runs as Execute. Add teams such as AD on Customer > Profiles, card Owner teams.' -Variant 'body2' -Sx @{ marginTop = '12px' }
            }
            foreach ($teamName in $ownerTeams) {
                $teamMode = [string]$executionModes[$teamName]
                New-UDGrid -Container -Spacing 2 -AlignItems 'flex-start' -Style @{ marginTop = '4px'; paddingTop = '8px'; borderTop = '1px solid #eef0f3' } -Children {
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 3 -Children {
                        New-UDTypography -Text $teamName -Variant 'subtitle2' -Sx @{ paddingTop = '8px' }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                        New-UDRadioGroup -Id "profileMode-$teamName" -Value $(if ($teamMode) { $teamMode } else { 'NotSet' }) -Disabled:(-not $canEdit) -Sx @{ flexDirection = 'row' } -Children {
                            New-UDRadio -Label 'Not set' -Value 'NotSet'
                            New-UDRadio -Label 'Execute' -Value 'Execute'
                            New-UDRadio -Label 'Verify' -Value 'Verify'
                            New-UDRadio -Label 'Handoff' -Value 'Handoff'
                        }
                        New-UDTypography -Text 'Baseline: Execute' -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '4px' }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                        New-UDTypography -Text $(if ($teamMode) { $modeHelp[$teamMode] } else { 'Not set: another chosen profile decides, otherwise Execute.' }) -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                    }
                }
            }
            New-UDGrid -Container -Spacing 2 -AlignItems 'flex-start' -Style @{ marginTop = '4px'; paddingTop = '8px'; borderTop = '1px solid #eef0f3' } -Children {
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 3 -Children {
                    New-UDTypography -Text 'SQL' -Variant 'subtitle2' -Sx @{ paddingTop = '8px' }
                }
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                    New-UDTypography -Text 'Execute, always' -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                }
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                    New-UDTypography -Text 'The team that runs the package.' -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                }
            }
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '12px' } } -Content {
                New-UDAlert -Severity 'info' -Text 'Delegation is the preferred setup: when the AD team grants the SQL deploy identity Create Computer objects on the SQL OU and Validated write to service principal name, set AD to Execute. A step that fails with access denied in Execute names Handoff as the remedy.'
            }
        }
    }

    # Phase 2 WP16 (plan P51, P24, mockup 8-1): how check results reach PSU, and the keys the run hosts sign them with.
    if ($editorKind -eq 'Profile') {
        $storedChannel = [string]$Editor.VerificationChannel
        New-UDCard -Content {
            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                New-UDChip -Label 'Verification' -Size 'small' -Color 'primary'
                New-UDTypography -Text 'How check results reach PSU' -Variant 'h6'
            }
            New-UDTypography -Text 'The channel of the definitions that use this profile. Not set leaves it to the other profiles; without any, the channel is Manual upload. A later layer wins. The profile that sets the channel owns the keys its run hosts sign the results with.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '4px' }
            New-UDGrid -Container -Spacing 3 -Style @{ marginTop = '4px' } -Children {
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                    New-UDRadioGroup -Id 'profileChannel' -Value $(if ($storedChannel) { $storedChannel } else { 'NotSet' }) -Disabled:(-not $canEdit) -Children {
                        New-UDRadio -Label 'Not set: an earlier layer decides, default Manual upload' -Value 'NotSet'
                        New-UDRadio -Label 'Manual upload: the run host signs the result of -CheckOnly; someone uploads it under Customer > Requests' -Value 'Manual'
                        New-UDRadio -Label 'Direct: PSU asks AD every 15 minutes for the gMSA and SPN requests; custom steps still need the run host''s result' -Value 'Direct'
                    }
                    if ($storedChannel -ceq 'Direct') {
                        New-UDTypography -Text 'Only where the PSU host sees the customer''s domain. PSU asks over LDAP, read-only, as the account it runs as.' -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '6px' }
                        New-UDButton -Text 'Test AD query' -Variant 'outlined' -Size 'small' -Disabled:(-not $canEdit) -Style @{ marginTop = '8px' } -OnClick {
                            try {
                                $test = Test-SqlWizardAppDirectChannel -ProfileId $editorId
                                Show-UDModal -Header { New-UDTypography -Text 'Test AD query' -Variant 'h6' } -Content {
                                    New-UDAlert -Severity $(if ($test.Success) { 'success' } else { 'error' }) -Text $(if ($test.Success) { 'PSU can check the gMSA and SPN requests of this profile.' } else { 'PSU cannot check the gMSA and SPN requests of this profile yet. Fix what is marked below, or use Manual upload.' })
                                    New-UDTypography -Text "Asked over LDAP as $($test.Identity), the account PSU runs as." -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '12px'; marginBottom = '4px' }
                                    foreach ($check in $test.Checks) {
                                        $mark = if ($check.Passed -eq $true) { [char]0x2714 } elseif ($check.Passed -eq $false) { [char]0x2718 } else { [char]0x2013 }
                                        $color = if ($check.Passed -eq $true) { '#166534' } elseif ($check.Passed -eq $false) { '#b91c1c' } else { '#6b7280' }
                                        New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '8px'; color = $color; fontWeight = 600 } } -Content {
                                            "$mark $($check.Label)"
                                            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginLeft = '20px'; fontSize = '13px'; fontWeight = 400; color = '#334155'; wordBreak = 'break-word' } } -Content { $check.Detail }
                                        }
                                    }
                                } -Footer {
                                    New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                } -FullWidth -MaxWidth 'md'
                            }
                            catch {
                                Show-UDToast -Message "The AD query was not run: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                    }
                }
                New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 7 -Children {
                    New-UDDynamic -Id "signingKeys-$editorId" -Content {
                        $keys = @(Get-SqlWizardAppSigningKey -ProfileId $editorId)
                        $acceptedKeys = @($keys | Where-Object -Property Accepted)
                        $canCreate = $canEdit -and $storedChannel -cin 'Manual', 'Direct'
                        $showNewKey = {
                            $NewKey = $args[0]
                            Show-UDModal -Header { New-UDTypography -Text "New signing key for $($NewKey.ProfileName)" -Variant 'h6' } -Content {
                                New-UDAlert -Severity 'warning' -Text 'Shown once. Store it now on each run host of this profile; PSU cannot show it again. Never send it by email or ticket.'
                                New-UDTypography -Text "Key $($NewKey.KeyId), valid until $($NewKey.ExpiresAt.ToLocalTime().ToString('yyyy-MM-dd'))" -Variant 'subtitle2' -Sx @{ marginTop = '12px' }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ fontFamily = 'Consolas, monospace'; backgroundColor = '#f1f5f9'; border = '1px solid #cbd5e1'; borderRadius = '4px'; padding = '8px 10px'; wordBreak = 'break-all' } } -Content { "$($NewKey.KeyId):$($NewKey.Secret)" }
                                New-UDTypography -Text 'On the run host, as the user who runs the package:' -Variant 'subtitle2' -Sx @{ marginTop = '12px' }
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ fontFamily = 'Consolas, monospace'; backgroundColor = '#0f172a'; color = '#e2e8f0'; borderRadius = '4px'; padding = '8px 10px'; whiteSpace = 'pre-wrap' } } -Content { "Set-Secret -Name SqlWizardResultKey -SecureStringSecret (Read-Host -Prompt 'Key' -AsSecureString)`n# paste the key above at the prompt; it starts with the key ID $($NewKey.KeyId)`n# setting up SecretManagement: administration guide, section Run host" }
                            } -Footer {
                                $copyText = "$($NewKey.KeyId):$($NewKey.Secret)"
                                New-UDButton -Text 'Copy key' -Variant 'outlined' -OnClick { Set-UDClipboard -Data $copyText -ToastOnSuccess }
                                New-UDButton -Text 'I stored it' -Variant 'contained' -OnClick { Hide-UDModal }
                            } -Persistent -FullWidth -MaxWidth 'md'
                        }
                        $keysBody = {
                            New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                                New-UDTypography -Text 'Signing keys' -Variant 'subtitle1' -Sx @{ fontWeight = 600 }
                                New-UDStack -Direction 'row' -Spacing 1 -Children {
                                    New-UDButton -Text 'Rotate' -Variant 'outlined' -Size 'small' -Disabled:(-not $canCreate -or $acceptedKeys.Count -eq 0) -OnClick {
                                        try {
                                            $newKey = New-SqlWizardAppSigningKey -ProfileId $editorId -Rotate -Confirm:$false
                                            Sync-UDElement -Id "signingKeys-$editorId"
                                            & $showNewKey $newKey
                                        }
                                        catch {
                                            Show-UDToast -Message "No key was created: $($_.Exception.Message)" -Duration 15000
                                        }
                                    }
                                    New-UDButton -Text '+ Key' -Variant 'contained' -Size 'small' -Disabled:(-not $canCreate) -OnClick {
                                        try {
                                            $newKey = New-SqlWizardAppSigningKey -ProfileId $editorId -Confirm:$false
                                            Sync-UDElement -Id "signingKeys-$editorId"
                                            & $showNewKey $newKey
                                        }
                                        catch {
                                            Show-UDToast -Message "No key was created: $($_.Exception.Message)" -Duration 15000
                                        }
                                    }
                                }
                            }
                            if (-not $storedChannel) {
                                New-UDTypography -Text $(if ($canEdit) { 'Choose a channel and save the profile to create keys.' } else { 'This profile sets no channel, so it owns no keys.' }) -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '6px' }
                            }
                            if ($keys.Count -eq 0) {
                                if ($storedChannel -ceq 'Manual') {
                                    New-UDAlert -Severity 'warning' -Text 'No key yet: PSU refuses every result of this profile''s run hosts. Create one with + Key.'
                                }
                            }
                            else {
                                $cell = @{ padding = '6px 8px'; borderBottom = '1px solid #eceef1'; textAlign = 'left'; verticalAlign = 'top' }
                                $tone = @{
                                    Active   = @{ backgroundColor = '#ecfdf3'; color = '#15803d'; border = '1px solid #a7e3bd' }
                                    Retiring = @{ backgroundColor = '#fff7e6'; color = '#a16207'; border = '1px solid #f3d38a' }
                                    Expired  = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
                                    Revoked  = @{ backgroundColor = '#f3f4f6'; color = '#6b7280'; border = '1px solid #d1d5db' }
                                }
                                New-UDElement -Tag 'table' -Attributes @{ style = @{ borderCollapse = 'collapse'; width = '100%'; fontSize = '14px'; marginTop = '6px' } } -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($heading in 'Key', 'Created', 'Expires', 'Days left', 'Status', '') {
                                            New-UDElement -Tag 'th' -Attributes @{ style = $cell + @{ color = '#1f3a5f'; background = '#fafbfc' } } -Content { $heading }
                                        }
                                    }
                                    foreach ($key in $keys) {
                                        $rowKeyId = $key.KeyId
                                        $faded = @{ color = $(if ($key.Accepted) { 'inherit' } else { '#9ca3af' }) }
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell + $faded + @{ fontFamily = 'Consolas, monospace' } } -Content { $key.KeyId }
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell + $faded } -Content {
                                                $key.CreatedAt.ToLocalTime().ToString('yyyy-MM-dd')
                                                New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#6b7280'; fontSize = '12px' } } -Content { "by $($key.CreatedBy)" }
                                            }
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell + $faded + @{ fontWeight = $(if ($key.Warning) { 600 } else { 400 }) } } -Content { $key.ExpiresAt.ToLocalTime().ToString('yyyy-MM-dd') }
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell + $faded } -Content { $(if ($key.Accepted) { [string]$key.DaysLeft } else { [string][char]0x2013 }) }
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell } -Content {
                                                New-UDChip -Label $key.Status -Size 'small' -Style ($tone[$key.Status] + @{ height = '20px' })
                                                if ($key.Status -eq 'Retiring') {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#6b7280'; fontSize = '12px' } } -Content { "accepted until $($key.AcceptedUntil.ToLocalTime().ToString('yyyy-MM-dd HH:mm'))" }
                                                }
                                                if ($key.Status -eq 'Revoked') {
                                                    New-UDElement -Tag 'div' -Attributes @{ style = @{ color = '#6b7280'; fontSize = '12px' } } -Content { "by $($key.RevokedBy), $($key.RevokedAt.ToLocalTime().ToString('yyyy-MM-dd'))" }
                                                }
                                            }
                                            New-UDElement -Tag 'td' -Attributes @{ style = $cell } -Content {
                                                if ($canEdit -and $key.Status -ne 'Revoked') {
                                                    New-UDButton -Text 'Revoke' -Variant 'text' -Size 'small' -Style @{ color = '#b91c1c' } -OnClick {
                                                        Show-UDModal -Header { New-UDTypography -Text "Revoke the signing key $rowKeyId?" -Variant 'h6' } -Content {
                                                            New-UDTypography -Text 'PSU refuses every result this key signs from now on, and its secret leaves PSU''s vault. Run hosts that still sign with it need a new key.' -Variant 'body2'
                                                        } -Footer {
                                                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                                            New-UDButton -Text 'Revoke' -Variant 'contained' -Style @{ backgroundColor = '#b91c1c' } -OnClick {
                                                                try {
                                                                    $null = Revoke-SqlWizardAppSigningKey -KeyId $rowKeyId -Confirm:$false
                                                                    Hide-UDModal
                                                                    Sync-UDElement -Id "signingKeys-$editorId"
                                                                }
                                                                catch {
                                                                    Show-UDToast -Message "The key was not revoked: $($_.Exception.Message)" -Duration 15000
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                foreach ($warningKey in @($keys | Where-Object -Property Warning)) {
                                    New-UDAlert -Severity 'warning' -Text "Key $($warningKey.KeyId) expires in $($warningKey.DaysLeft) day(s). Results it signs are refused after $($warningKey.ExpiresAt.ToLocalTime().ToString('yyyy-MM-dd')). Rotate it."
                                }
                            }
                            New-UDTypography -Text 'Rotate creates a new key, shown once; the older keys stay accepted for 7 days, never after their expiry. Revoke refuses a key at once. From 14 days before the expiry, this card and the start page warn administrators.' -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '6px' }
                        }
                        if ($storedChannel -ceq 'Direct') {
                            # With Direct the keys sign only the results of custom steps, so they stay folded until a key exists.
                            New-UDElement -Tag 'details' -Attributes $(if ($keys.Count -gt 0) { @{ open = $true } } else { @{} }) -Content {
                                New-UDElement -Tag 'summary' -Attributes @{ style = @{ cursor = 'pointer'; fontWeight = 600; color = '#1f3a5f' } } -Content { "Keys for custom step results ($($keys.Count))" }
                                New-UDTypography -Text 'With Direct, PSU checks the gMSA and SPN requests itself. A key is needed only for requests of custom steps, which the run host''s signed -CheckOnly result verifies.' -Variant 'body2' -Sx @{ color = 'text.secondary'; marginTop = '6px'; marginBottom = '6px' }
                                . $keysBody
                            }
                        }
                        else {
                            . $keysBody
                        }
                    }
                }
            }
        }
    }
}
