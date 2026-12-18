function Show-SqlWizardAppProfileEditor {
    <#
    .SYNOPSIS
        Draws the settings editor of one profile on a page of the app.

    .DESCRIPTION
        Draws a header card with the profile's path, name, and the number of
        settings it sets, then one card per wizard step with a row for each
        setting the layer offers: the label, the input, the value the field
        inherits, and a one-line explanation (phase 2 plan P16). An empty
        field inherits; a yes-or-no setting offers Yes, No, and Inherit; a
        list of fixed choices offers (none) to set an empty list. An
        environment profile shows its setup media access in the step 2 card,
        and Save writes it with Set-SqlWizardAppProfile. Save reads
        every field with Get-SqlWizardAppProfileEditorInput and writes them
        in one step with Set-SqlWizardAppProfileSetting -Values, which checks
        the values as the wizard does. A caller who may not edit sees the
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
        Show-SqlWizardAppProfileEditor -Editor (Get-SqlWizardAppProfileEditor -Kind Site -Id $siteId) -BackUrl '/profiles'

        Draws the editor of a site profile with Cancel and Save.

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
    $mediaMode = [string]$Editor.MediaMode
    $kindLabel = switch ($editorKind) {
        'Baseline' { 'Baseline profile' }
        'Environment' { 'Environment profile' }
        default { 'Site profile' }
    }
    $introduction = switch ($editorKind) {
        'Baseline' { 'The defaults of the whole service, for every customer. Environment and site profiles override them, and an install definition overrides them all.' }
        'Environment' { 'What changes with Dev, Test, or Prod. An empty field inherits the value shown below it; domain, media, accounts, and groups are set on the sites.' }
        default { 'What changes with the place: domain, media shares, accounts, groups, and the certificate. An empty field inherits the value shown below it.' }
    }
    $editorTitle = if ($editorKind -eq 'Baseline') { 'Baseline profile' } elseif ($editorKind -eq 'Site') { "Settings of site $editorName" } else { "Settings of $editorName" }

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text $Editor.Path -Variant 'caption' -Sx @{ color = 'text.secondary' }
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDTypography -Text $editorTitle -Variant 'h5'
                    New-UDChip -Label $kindLabel -Size 'small' -Variant 'outlined'
                    New-UDChip -Label "$($Editor.SetCount) of $($fields.Count) set" -Size 'small' -Color 'primary' -Variant 'outlined'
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
                            $values = Get-SqlWizardAppProfileEditorInput -Kind $editorKind
                            $null = Set-SqlWizardAppProfileSetting -Kind $editorKind -Id $editorId -Values $values -Confirm:$false
                            if ($mediaMode) {
                                $newMediaMode = [string](Get-UDElement -Id 'profileMediaMode').value
                                if ($newMediaMode -and $newMediaMode -ne $mediaMode) {
                                    $null = Set-SqlWizardAppProfile -Kind Environment -Id $editorId -MediaMode $newMediaMode -Confirm:$false
                                }
                            }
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
                                New-UDSelect -Id $fieldId -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -DefaultValue $(if ($field.IsSet) { [string]$value } else { 'inherit' }) -Option {
                                    New-UDSelectOption -Name '(inherit)' -Value 'inherit'
                                    foreach ($choice in $choices) {
                                        New-UDSelectOption -Name $choice -Value $choice
                                    }
                                }
                            }
                            'ChoiceList' {
                                $choices = @($field.Choices)
                                $chosen = if ($field.IsSet -and @($value).Count -eq 0) { @('(none)') } else { @($value | Where-Object -FilterScript { $_ }) }
                                New-UDSelect -Id $fieldId -Variant 'outlined' -FullWidth -Multiple -Checkbox -Disabled:(-not $canEdit) -DefaultValue $chosen -Option {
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
                                New-UDSelect -Id "$fieldId-type" -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -DefaultValue $accountType -Option {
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
                                New-UDTextbox -Id $fieldId -Variant 'outlined' -FullWidth -Disabled:(-not $canEdit) -Placeholder 'inherited' -Value $(if ($field.IsSet) { [string]$value } else { '' })
                            }
                        }
                        if ($field.Inherited) {
                            New-UDTypography -Text "$($field.InheritedFrom): $($field.Inherited)" -Variant 'caption' -Sx @{ color = 'text.secondary'; display = 'block'; marginTop = '4px' }
                        }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                        New-UDTypography -Text $field.Help -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                    }
                }
            }
            if ($mediaMode -and $step.Name -eq '2') {
                New-UDGrid -Container -Spacing 2 -AlignItems 'flex-start' -Style @{ marginTop = '4px'; paddingTop = '8px'; borderTop = '1px solid #eef0f3' } -Children {
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 3 -Children {
                        New-UDTypography -Text 'Setup media access' -Variant 'subtitle2' -Sx @{ paddingTop = '8px' }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                        New-UDRadioGroup -Id 'profileMediaMode' -Value $mediaMode -Disabled:(-not $canEdit) -Children {
                            New-UDRadio -Label 'Copy the media to the node' -Value 'Copy'
                            New-UDRadio -Label 'Read the media from the share (CredSSP)' -Value 'CredSsp'
                        }
                    }
                    New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 5 -Children {
                        New-UDTypography -Text 'Copy is the safe default: the package copies the setup media to each node first. CredSSP reads it from the share and sends the run credential to the node; choose it only where copying is not possible.' -Variant 'body2' -Sx @{ color = 'text.secondary'; paddingTop = '8px' }
                    }
                }
            }
        }
    }
}