function Show-SqlWizardAppPolicyRuleAdder {
    <#
    .SYNOPSIS
        Draws the + Rule button of a setting in the profile editor.

    .DESCRIPTION
        Closed, it draws + Rule. Open, it offers one button per rule the
        setting allows besides Lock, which is the switch next to the value
        (phase 2 plan P34): Range (for the memory left for Windows: At least),
        Required, and Forbidden, plus Cancel. A chosen rule appears as an
        empty box (Show-SqlWizardAppPolicyRule) in its element
        profileSetting-<setting>-rule-<Type>-row, and the button closes
        again. The adder sits in profileSetting-<setting>-rule-add. The
        function exists so that click handlers, which PowerShell Universal
        runs in another runspace, can reach it as a module command.

    .PARAMETER Field
        One field of Get-SqlWizardAppProfileEditor, with Name, Kind, and
        PolicyTypes.

    .PARAMETER Open
        Draws the choice of rules instead of the + Rule button.

    .EXAMPLE
        Show-SqlWizardAppPolicyRuleAdder -Field $field

        Draws + Rule for the field.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Field,

        [Parameter()]
        [switch]
        $Open
    )

    $adderField = $Field
    $fieldId = "profileSetting-$($Field.Name)"
    $addId = "$fieldId-rule-add"

    if (-not $Open) {
        New-UDButton -Text '+ Rule' -Variant 'text' -Size 'small' -OnClick {
            Set-UDElement -Id $addId -Content { Show-SqlWizardAppPolicyRuleAdder -Field $adderField -Open }
        }
        return
    }

    New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; flexWrap = 'wrap'; alignItems = 'center'; gap = '4px'; marginTop = '4px' } } -Content {
        New-UDTypography -Text 'Add a rule:' -Variant 'caption' -Sx @{ color = 'text.secondary'; marginRight = '4px' }
        foreach ($ruleType in @($Field.PolicyTypes | Where-Object -FilterScript { $_ -and $_ -ne 'Lock' })) {
            $adderType = [string]$ruleType
            $label = if ($adderType -eq 'Range' -and $Field.Kind -eq 'Computed') { 'At least' } else { $adderType }
            New-UDButton -Text $label -Variant 'outlined' -Size 'small' -OnClick {
                Set-UDElement -Id "$fieldId-rule-$adderType-row" -Content { Show-SqlWizardAppPolicyRule -Field $adderField -Type $adderType }
                Set-UDElement -Id $addId -Content { Show-SqlWizardAppPolicyRuleAdder -Field $adderField }
            }
        }
        New-UDButton -Text 'Cancel' -Variant 'text' -Size 'small' -OnClick {
            Set-UDElement -Id $addId -Content { Show-SqlWizardAppPolicyRuleAdder -Field $adderField }
        }
    }
}
