function Test-SqlWizardPolicyRule {
    <#
    .SYNOPSIS
        Checks the policy rules of a profile or of the baseline.

    .DESCRIPTION
        Returns one validation error (Step, Field, Message) per problem in the
        rules a profile or the baseline is about to store (phase 2 plan P34):
        an unknown setting, a rule type the setting does not allow (see
        Get-SqlWizardPolicyCatalog), a second rule of the same type on one
        setting, a Lock on a setting the profile does not set (a Lock always
        keeps the profile's own value), a Range without a whole-number bound
        or with its minimum above its maximum, a Forbidden rule without values
        or with a value that is not one of the setting's choices, and a reason
        longer than 300 characters. Returns nothing when every rule is valid.

    .PARAMETER Policy
        Rules as hashtables or objects with setting, type, and, by type, min,
        max, or values, plus an optional reason.

    .PARAMETER Settings
        Settings of the same profile; a Lock needs its setting set here.

    .EXAMPLE
        Test-SqlWizardPolicyRule -Policy @(@{ setting = 'maxDop'; type = 'Range'; min = 1; max = 8 }) -Settings @{}

        Returns nothing: MAXDOP allows a range from 1 to 8.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [System.Object[]]
        $Policy,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings
    )

    $catalog = @{}
    foreach ($entry in Get-SqlWizardPolicyCatalog) {
        $catalog[$entry.Name] = $entry
    }
    $read = {
        param ($Rule, [string]$Key)
        if ($Rule -is [System.Collections.IDictionary]) { $Rule[$Key] } else { $Rule.$Key }
    }
    $isWhole = {
        param ($Value)
        $number = 0L
        $null -ne $Value -and "$Value".Trim().Length -gt 0 -and [long]::TryParse("$Value".Trim(), [ref]$number)
    }
    $fail = {
        param ([int]$Step, [string]$Field, [string]$Message)
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ValidationError'
            Step       = $Step
            Field      = $Field
            Message    = $Message
        }
    }

    $seen = @{}
    foreach ($rule in @($Policy | Where-Object -FilterScript { $null -ne $_ })) {
        $setting = [string](& $read $rule 'setting')
        $type = [string](& $read $rule 'type')
        $entry = $catalog[$setting]
        if (-not $entry) {
            & $fail 0 $setting "A policy cannot name '$setting': it is not a setting of the wizard."
            continue
        }
        if ($type -cnotin $entry.Types) {
            & $fail $entry.Step $setting "$($entry.Label) allows the rules $($entry.Types -join ', '), not '$type'."
            continue
        }
        $key = "$setting|$type"
        if ($seen.ContainsKey($key)) {
            & $fail $entry.Step $setting "$($entry.Label) has a second $type rule; keep one."
            continue
        }
        $seen[$key] = $true

        switch ($type) {
            'Lock' {
                if (-not $Settings.Contains($setting) -or $null -eq $Settings[$setting]) {
                    & $fail $entry.Step $setting "A lock keeps the value this profile sets: set $($entry.Label) first."
                }
            }
            'Range' {
                $min = & $read $rule 'min'
                $max = & $read $rule 'max'
                $hasMin = $null -ne $min -and "$min".Trim().Length -gt 0
                $hasMax = $null -ne $max -and "$max".Trim().Length -gt 0
                if (-not $hasMin -and -not $hasMax) {
                    & $fail $entry.Step $setting "A range for $($entry.Label) needs a minimum, a maximum, or both."
                }
                elseif (($hasMin -and -not (& $isWhole $min)) -or ($hasMax -and -not (& $isWhole $max))) {
                    & $fail $entry.Step $setting "The range for $($entry.Label) takes whole numbers."
                }
                elseif ($hasMin -and $hasMax -and [long]"$min".Trim() -gt [long]"$max".Trim()) {
                    & $fail $entry.Step $setting "The range for $($entry.Label) has its minimum $min above its maximum $max."
                }
            }
            'Forbidden' {
                $values = @(& $read $rule 'values' | Where-Object -FilterScript { $null -ne $_ -and "$_".Trim().Length -gt 0 })
                if ($values.Count -eq 0) {
                    & $fail $entry.Step $setting "A Forbidden rule for $($entry.Label) needs at least one value."
                }
                elseif ($entry.Choices.Count -gt 0) {
                    $unknown = @($values | Where-Object -FilterScript { "$_".Trim() -notin $entry.Choices })
                    if ($unknown.Count -gt 0) {
                        & $fail $entry.Step $setting "$($entry.Label) has no choice $($unknown -join ', '); choose from $($entry.Choices -join ', ')."
                    }
                }
            }
        }

        $reason = [string](& $read $rule 'reason')
        if ($reason.Length -gt 300) {
            & $fail $entry.Step $setting "The reason for the $type rule on $($entry.Label) is longer than 300 characters."
        }
    }
}
