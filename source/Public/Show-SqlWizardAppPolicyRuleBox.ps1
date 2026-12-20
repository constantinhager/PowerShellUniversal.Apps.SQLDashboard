function Show-SqlWizardAppPolicyRuleBox {
    <#
    .SYNOPSIS
        Draws the rule box of one setting in the profile editor.

    .DESCRIPTION
        Draws the rules a profile may set on one setting, besides the Lock
        switch next to the value (phase 2 plan P34): one row per rule type
        the setting allows, each with a check box that turns the rule on, the
        inputs of the rule, and an optional reason that step 10 shows instead
        of the message the app writes. Range takes a minimum and a maximum
        (the computed memory left for Windows only a minimum), Required takes
        nothing, and Forbidden takes the forbidden choices, account types, or
        for a text setting one value per line. A setting that allows Lock
        gets a row for the reason of the lock. Get-SqlWizardAppProfileEditorPolicy
        reads the inputs by their IDs, which start with profileSetting- and
        the setting name. The function exists so that the + Rule button,
        whose handler PowerShell Universal runs in another runspace, can
        reach it as a module command.

    .PARAMETER Field
        One field of Get-SqlWizardAppProfileEditor, with Name, Kind,
        PolicyTypes, PolicyChoices, and Rules.

    .PARAMETER Disabled
        Shows the rules without letting the user change them.

    .EXAMPLE
        Show-SqlWizardAppPolicyRuleBox -Field $field

        Draws the rule rows of the field's setting.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The parameters of the row script block and -Disabled are read inside nested script blocks, which the analyzer does not follow.')]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Field,

        [Parameter()]
        [switch]
        $Disabled
    )

    $fieldId = "profileSetting-$($Field.Name)"
    $rules = if ($Field.Rules -is [System.Collections.IDictionary]) { $Field.Rules } else { @{} }
    $types = @($Field.PolicyTypes)
    $accountNames = @{ Gmsa = 'gMSA'; DomainUser = 'Domain user'; Virtual = 'Virtual account' }

    $row = {
        param ([string]$Type, [string]$Title, [scriptblock]$Inputs)
        $rule = $rules[$Type]
        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexWrap = 'wrap'; alignItems = 'center'; gap = '8px'; marginTop = '6px' } } -Content {
            if ($Type -eq 'Lock') {
                New-UDTypography -Text $Title -Variant 'body2' -Sx @{ width = '150px'; paddingLeft = '6px' }
            }
            else {
                New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '150px' } } -Content {
                    New-UDCheckBox -Id "$fieldId-rule-$Type" -Label $Title -Checked ($null -ne $rule) -Disabled:$Disabled
                }
            }
            if ($Inputs) {
                & $Inputs $rule
            }
            New-UDTextbox -Id "$fieldId-rule-$Type-reason" -Variant 'outlined' -Disabled:$Disabled -Placeholder 'Reason (optional), shown in step 10' -Value $(if ($rule) { [string]$rule['reason'] } else { '' }) -Sx @{ flexGrow = '1'; minWidth = '220px' }
        }
    }

    New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = '#f8fafc'; border = '1px solid #e2e8f0'; borderRadius = '6px'; padding = '6px 10px 10px'; marginTop = '8px' } } -Content {
        New-UDTypography -Text 'Rules: a definition that breaks one cannot be saved as a version or generated.' -Variant 'caption' -Sx @{ color = 'text.secondary' }
        if ('Range' -in $types) {
            & $row 'Range' $(if ($Field.Kind -eq 'Computed') { 'At least (MB)' } else { 'Range' }) {
                param ($Rule)
                $minimum = if ($Rule -and $null -ne $Rule['min']) { [string]$Rule['min'] } else { '' }
                $maximum = if ($Rule -and $null -ne $Rule['max']) { [string]$Rule['max'] } else { '' }
                New-UDTextbox -Id "$fieldId-rule-Range-min" -Variant 'outlined' -Disabled:$Disabled -Placeholder $(if ($Field.Kind -eq 'Computed') { 'for example 4096' } else { 'from' }) -Value $minimum -Sx @{ width = '130px' }
                if ($Field.Kind -ne 'Computed') {
                    New-UDTextbox -Id "$fieldId-rule-Range-max" -Variant 'outlined' -Disabled:$Disabled -Placeholder 'to' -Value $maximum -Sx @{ width = '130px' }
                }
            }
        }
        if ('Required' -in $types) {
            & $row 'Required' 'Required' $null
        }
        if ('Forbidden' -in $types) {
            & $row 'Forbidden' 'Forbidden' {
                param ($Rule)
                $forbidden = if ($Rule) { @($Rule['values'] | Where-Object -FilterScript { $_ }) } else { @() }
                $choices = @($Field.PolicyChoices | Where-Object -FilterScript { $_ })
                if ($choices.Count -gt 0) {
                    New-UDSelect -Id "$fieldId-rule-Forbidden-values" -Variant 'outlined' -Multiple -Checkbox -Disabled:$Disabled -DefaultValue $forbidden -Sx @{ minWidth = '220px' } -Option {
                        foreach ($choice in $choices) {
                            New-UDSelectOption -Name $(if ($Field.Kind -eq 'Account') { $accountNames[$choice] } else { $choice }) -Value $choice
                        }
                    }
                }
                else {
                    New-UDTextbox -Id "$fieldId-rule-Forbidden-values" -Variant 'outlined' -Multiline -Rows 2 -Disabled:$Disabled -Placeholder 'One value per line' -Value ($forbidden -join "`n") -Sx @{ minWidth = '220px' }
                }
            }
        }
        if ('Lock' -in $types) {
            & $row 'Lock' 'Reason for the lock' $null
        }
    }
}
