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
                            $null = Set-SqlWizardAppProfileSetting -Kind $editorKind -Id $editorId -Values $values -Policy $policy -Confirm:$false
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
}