function ConvertTo-SqlWizardPolicyRule {
    <#
    .SYNOPSIS
        Brings policy rules into the form the store keeps.

    .DESCRIPTION
        Returns each rule as an ordered dictionary with setting and type, then
        by type value (Lock), min and max as whole numbers (Range), or values
        (Forbidden, with the casing of the setting's choices), and reason when
        one is given. A Lock always takes the value the profile sets now
        (phase 2 plan P34), so a changed setting keeps its lock in step. With
        -DropUnsetLock a Lock whose setting the profile no longer sets is left
        out, as happens when settings are saved without new rules. Rules are
        sorted by setting and type, so the stored JSON is stable. Call
        Test-SqlWizardPolicyRule first; this function does not validate.

    .PARAMETER Policy
        Rules as hashtables or objects.

    .PARAMETER Settings
        Settings of the same profile; a Lock takes its value from here.

    .PARAMETER DropUnsetLock
        Leaves out a Lock whose setting is not set.

    .EXAMPLE
        ConvertTo-SqlWizardPolicyRule -Policy @(@{ setting = 'tcpPort'; type = 'Lock' }) -Settings @{ tcpPort = 5000 }

        Returns the rule with the value 5000.

    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [System.Object[]]
        $Policy,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings,

        [Parameter()]
        [switch]
        $DropUnsetLock
    )

    $catalog = @{}
    foreach ($entry in Get-SqlWizardPolicyCatalog) {
        $catalog[$entry.Name] = $entry
    }
    $read = {
        param ($Rule, [string]$Key)
        if ($Rule -is [System.Collections.IDictionary]) { $Rule[$Key] } else { $Rule.$Key }
    }

    $rules = foreach ($rule in @($Policy | Where-Object -FilterScript { $null -ne $_ })) {
        $setting = [string](& $read $rule 'setting')
        $type = [string](& $read $rule 'type')
        $converted = [ordered]@{ setting = $setting; type = $type }
        $isSet = $Settings.Contains($setting) -and $null -ne $Settings[$setting]
        if ($type -ceq 'Lock' -and -not $isSet -and $DropUnsetLock) {
            continue
        }
        switch ($type) {
            'Lock' {
                $converted['value'] = if ($isSet) { $Settings[$setting] } else { $null }
            }
            'Range' {
                foreach ($bound in 'min', 'max') {
                    $value = & $read $rule $bound
                    if ($null -ne $value -and "$value".Trim().Length -gt 0) {
                        $converted[$bound] = [long]"$value".Trim()
                    }
                }
            }
            'Forbidden' {
                $choices = if ($catalog[$setting]) { $catalog[$setting].Choices } else { @() }
                $converted['values'] = @(& $read $rule 'values' | Where-Object -FilterScript { $null -ne $_ -and "$_".Trim().Length -gt 0 } | ForEach-Object -Process {
                        $text = "$_".Trim()
                        $choice = $choices | Where-Object -FilterScript { $_ -eq $text } | Select-Object -First 1
                        if ($choice) { $choice } else { $text }
                    } | Select-Object -Unique)
            }
        }
        $reason = ([string](& $read $rule 'reason')).Trim()
        if ($reason) {
            $converted['reason'] = $reason
        }
        $converted
    }

    foreach ($rule in @($rules | Sort-Object -Property { $_['setting'] }, { $_['type'] })) {
        $rule
    }
}
