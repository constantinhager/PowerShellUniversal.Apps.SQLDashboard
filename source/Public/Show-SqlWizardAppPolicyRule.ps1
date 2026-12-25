function Show-SqlWizardAppPolicyRule {
    <#
    .SYNOPSIS
        Draws one rule of a setting in the profile editor.

    .DESCRIPTION
        Draws one Range, Required, or Forbidden rule under a setting of the
        profile editor as a small box (phase 2 plan P34, mockups chosen
        2026-12-20): the rule's name, its inputs, an optional reason that
        step 10 shows when the rule is broken, and Remove, which takes the
        box off the page so the next Save drops the rule. Range takes a
        minimum and a maximum (the computed memory left for Windows only a
        minimum), Required takes nothing, and Forbidden takes the forbidden
        choices, account types, or for a text setting one value per line.
        The box sits in the element profileSetting-<setting>-rule-<Type>-row
        that Show-SqlWizardAppProfileEditor draws, and carries a hidden
        marker profileSetting-<setting>-rule-<Type> with the value on, which
        Get-SqlWizardAppProfileEditorPolicy reads. The function exists so that
        click handlers, which PowerShell Universal runs in another runspace,
        can reach it as a module command.

    .PARAMETER Field
        One field of Get-SqlWizardAppProfileEditor, with Name, Kind,
        PolicyChoices, and Rules.

    .PARAMETER Type
        The rule to draw: Range, Required, or Forbidden.

    .PARAMETER Disabled
        Shows the rule without letting the user change or remove it.

    .EXAMPLE
        Show-SqlWizardAppPolicyRule -Field $field -Type 'Forbidden'

        Draws the Forbidden rule of the field, filled in when the profile stores one.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Read in nested script blocks and the Remove handler, which the analyzer does not follow.')]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Field,

        [Parameter(Mandatory)]
        [ValidateSet('Range', 'Required', 'Forbidden')]
        [string]
        $Type,

        [Parameter()]
        [switch]
        $Disabled
    )

    $fieldId = "profileSetting-$($Field.Name)"
    $rowId = "$fieldId-rule-$Type-row"
    $rules = if ($Field.Rules -is [System.Collections.IDictionary]) { $Field.Rules } else { @{} }
    $rule = $rules[$Type]
    $isMemory = $Field.Kind -eq 'Computed'
    $title = switch ($Type) {
        'Range' { if ($isMemory) { 'At least (MB)' } else { 'Range' } }
        'Required' { 'Required' }
        'Forbidden' { 'Forbidden' }
    }
    $accountNames = @{ Gmsa = 'gMSA'; DomainUser = 'Domain user'; Virtual = 'Virtual account' }

    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexWrap = 'wrap'; alignItems = 'center'; gap = '8px'; backgroundColor = '#f5f8fc'; border = '1px solid #dbe4ef'; borderRadius = '6px'; padding = '6px 10px'; marginTop = '6px' } } -Content {
        New-UDTextbox -Id "$fieldId-rule-$Type" -Value 'on' -Style @{ display = 'none' }
        New-UDTypography -Text $title -Variant 'body2' -Sx @{ fontWeight = '600'; minWidth = '80px' }
        switch ($Type) {
            'Range' {
                $minimum = if ($rule -and $null -ne $rule['min']) { [string]$rule['min'] } else { '' }
                $maximum = if ($rule -and $null -ne $rule['max']) { [string]$rule['max'] } else { '' }
                New-UDTextbox -Id "$fieldId-rule-Range-min" -Variant 'outlined' -Disabled:$Disabled -Placeholder $(if ($isMemory) { 'for example 4096' } else { 'from' }) -Value $minimum -Sx @{ width = '120px' }
                if (-not $isMemory) {
                    New-UDTextbox -Id "$fieldId-rule-Range-max" -Variant 'outlined' -Disabled:$Disabled -Placeholder 'to' -Value $maximum -Sx @{ width = '120px' }
                }
            }
            'Forbidden' {
                $forbidden = if ($rule) { @($rule['values'] | Where-Object -FilterScript { $_ }) } else { @() }
                $choices = @($Field.PolicyChoices | Where-Object -FilterScript { $_ })
                if ($choices.Count -gt 0) {
                    New-UDSelect -Id "$fieldId-rule-Forbidden-values" -Variant 'outlined' -Multiple -Checkbox -Disabled:$Disabled -DefaultValue $forbidden -Sx @{ minWidth = '200px'; '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Option {
                        foreach ($choice in $choices) {
                            New-UDSelectOption -Name $(if ($Field.Kind -eq 'Account') { $accountNames[$choice] } else { $choice }) -Value $choice
                        }
                    }
                }
                else {
                    New-UDTextbox -Id "$fieldId-rule-Forbidden-values" -Variant 'outlined' -Multiline -Rows 2 -Disabled:$Disabled -Placeholder 'One value per line' -Value ($forbidden -join "`n") -Sx @{ minWidth = '200px'; '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } }
                }
            }
        }
        New-UDTextbox -Id "$fieldId-rule-$Type-reason" -Variant 'outlined' -Disabled:$Disabled -Placeholder 'Reason (optional)' -Value $(if ($rule) { [string]$rule['reason'] } else { '' }) -Sx @{ flexGrow = '1'; minWidth = '180px' }
        if (-not $Disabled) {
            New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                Set-UDElement -Id $rowId -Content { }
            }
        }
    }
}
