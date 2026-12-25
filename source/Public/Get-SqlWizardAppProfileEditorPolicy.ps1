function Get-SqlWizardAppProfileEditorPolicy {
    <#
    .SYNOPSIS
        Reads the policy rules of the profile editor's fields.

    .DESCRIPTION
        Reads the Lock switch next to each value, with the reason beside it,
        and the rule boxes of the profile editor that
        Show-SqlWizardAppProfileEditor and Show-SqlWizardAppPolicyRule draw,
        and returns one rule per switch that is on and per box on the page: setting, type, the minimum and maximum of a
        range, the forbidden values, and the reason when one is typed (phase 2
        plan P34). A box the user removed, or the page never drew, adds no rule. Set-
        SqlWizardAppProfileSetting -Policy checks and stores them.

    .EXAMPLE
        Set-SqlWizardAppProfileSetting -Kind Profile -Id $profileId -Values (Get-SqlWizardAppProfileEditorInput) -Policy (Get-SqlWizardAppProfileEditorPolicy)

        Saves the values and the rules of the profile editor.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param ()

    # An element the page has not drawn reads as empty.
    $read = {
        param ([string]$Id, [string]$Property = 'value')
        $element = try { Get-UDElement -Id $Id } catch { $null }
        if ($element -is [System.Collections.IDictionary]) { $element[$Property] } elseif ($element) { $element.$Property }
    }
    $isOn = {
        param ([string]$Id)
        $checked = & $read $Id 'checked'
        if ($null -eq $checked) { $checked = & $read $Id 'value' }
        [bool]$checked -and [string]$checked -ne 'False'
    }

    foreach ($entry in Get-SqlWizardPolicyCatalog) {
        $fieldId = "profileSetting-$($entry.Name)"
        foreach ($type in $entry.Types) {
            # A rule box carries a hidden marker with the value on; Remove takes it off the page with the box.
            $on = if ($type -eq 'Lock') { & $isOn "$fieldId-lock" } else { [string](& $read "$fieldId-rule-$type") -eq 'on' }
            if (-not $on) {
                continue
            }
            $rule = @{ setting = $entry.Name; type = $type }
            switch ($type) {
                'Range' {
                    foreach ($bound in 'min', 'max') {
                        $text = [string](& $read "$fieldId-rule-Range-$bound")
                        if (-not [string]::IsNullOrWhiteSpace($text)) {
                            $rule[$bound] = $text.Trim()
                        }
                    }
                }
                'Forbidden' {
                    $raw = & $read "$fieldId-rule-Forbidden-values"
                    $items = if ($raw -is [string]) { $raw -split '\r?\n' } else { @($raw) }
                    $rule['values'] = @($items | ForEach-Object -Process { ([string]$_).Trim() } | Where-Object -FilterScript { $_ })
                }
            }
            $reason = [string](& $read $(if ($type -eq 'Lock') { "$fieldId-lock-reason" } else { "$fieldId-rule-$type-reason" }))
            if (-not [string]::IsNullOrWhiteSpace($reason)) {
                $rule['reason'] = $reason.Trim()
            }
            $rule
        }
    }
}
