function Get-SqlWizardPolicyViolation {
    <#
    .SYNOPSIS
        Checks the effective settings of every node against the policies.

    .DESCRIPTION
        Evaluates the rules of the baseline and of the chosen profiles (phase 2
        plan P17, P34) on the effective configuration of each node, after the
        merge, and returns one SqlWizard.PolicyViolation per broken rule and
        node. A Lock is broken when the effective value differs from the value
        the locking profile sets (a later layer or the definition changed it),
        a Range when a whole-number value lies outside its bounds (for
        memoryLeftMB: the node's RAM minus max server memory), Required when
        the value is empty, and Forbidden when the value, an item of a list,
        or the type of a service account is one of its values. A value the
        node computes only at run time is not checked by a Range.

        Each violation has ComputerName, Setting, Label, Step, Type, Value
        (readable), ValueOrigin (the layer that set the value), Rule (short
        text, such as "Range 1 to 8"), RuleOrigin (Baseline or a profile such
        as Environment Prod), Reason (the rule's own reason, may be empty),
        and Message (the reason, or a sentence the function writes).

    .PARAMETER Configuration
        Effective configurations from Merge-SqlWizardConfiguration, one per node.

    .PARAMETER Node
        Nodes with ComputerName and MemoryGB, for memoryLeftMB.

    .PARAMETER Layers
        Baseline policies (BaselinePolicies) and chosen profiles with Origin
        and Policies, in the shape of Get-SqlWizardDefinitionLayer.

    .EXAMPLE
        Get-SqlWizardPolicyViolation -Configuration $configurations -Node $state.Nodes -Layers $state.Layers

        Returns, for example, the violation of a MAXDOP of 16 against the
        Range 1 to 8 of Environment Prod.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Configuration,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Node = @(),

        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Object]
        $Layers
    )

    $catalog = @{}
    foreach ($entry in Get-SqlWizardPolicyCatalog) {
        $catalog[$entry.Name] = $entry
    }
    $read = {
        param ($Rule, [string]$Key)
        if ($Rule -is [System.Collections.IDictionary]) { $Rule[$Key] } else { $Rule.$Key }
    }
    # Compact JSON with sorted keys, so two accounts compare equal whatever their key order.
    $canonical = {
        param ($Value)
        $sort = $null
        $sort = {
            param ($Item)
            if ($Item -is [System.Collections.IDictionary]) {
                $sorted = [ordered]@{}
                foreach ($key in @($Item.Keys | Sort-Object)) {
                    $sorted[[string]$key] = & $sort $Item[$key]
                }
                return $sorted
            }
            if ($Item -is [System.Collections.IEnumerable] -and $Item -isnot [string]) {
                return , @(foreach ($element in $Item) { & $sort $element })
            }
            $Item
        }
        if ($null -eq $Value) { return '' }
        ConvertTo-Json -InputObject (& $sort $Value) -Depth 16 -Compress
    }
    $isEmpty = {
        param ($Value)
        if ($null -eq $Value) { return $true }
        if ($Value -is [string]) { return $Value.Trim().Length -eq 0 }
        if ($Value -is [System.Collections.IDictionary]) { return $Value.Count -eq 0 }
        if ($Value -is [System.Collections.IEnumerable]) { return @($Value | Where-Object -FilterScript { $null -ne $_ -and "$_".Trim().Length -gt 0 }).Count -eq 0 }
        $false
    }
    $asNumber = {
        param ($Value)
        $number = 0L
        if ($null -ne $Value -and $Value -isnot [bool] -and [long]::TryParse("$Value", [ref]$number)) { $number } else { $null }
    }
    $show = {
        param ([string]$Name, $Value)
        if ($Name -ceq 'memoryLeftMB') { return "$Value MB" }
        if (& $isEmpty $Value) { return 'not set' }
        Format-SqlWizardSettingValue -Name $Name -Value $Value
    }

    $rules = @(
        foreach ($rule in @($Layers.BaselinePolicies | Where-Object -FilterScript { $null -ne $_ })) {
            @{ Rule = $rule; Origin = 'Baseline' }
        }
        foreach ($chosenProfile in @($Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
            foreach ($rule in @($chosenProfile.Policies | Where-Object -FilterScript { $null -ne $_ })) {
                @{ Rule = $rule; Origin = [string]$chosenProfile.Origin }
            }
        }
    )
    if ($rules.Count -eq 0) {
        return
    }

    foreach ($configuration in $Configuration) {
        $settings = $configuration.Settings
        $nodeItem = $Node | Where-Object -FilterScript { $_.ComputerName -eq $configuration.ComputerName } | Select-Object -First 1
        foreach ($item in $rules) {
            $rule = $item.Rule
            $setting = [string](& $read $rule 'setting')
            $type = [string](& $read $rule 'type')
            $entry = $catalog[$setting]
            if (-not $entry) {
                continue
            }
            $label = $entry.Label
            $valueOrigin = if ($configuration.Origin -and $configuration.Origin.ContainsKey($setting)) { [string]$configuration.Origin[$setting] } else { '' }
            if ($setting -ceq 'memoryLeftMB') {
                $memoryGB = & $asNumber $nodeItem.MemoryGB
                $maxMemoryMB = & $asNumber $settings['maxMemoryMB']
                $value = if ($null -ne $memoryGB -and $null -ne $maxMemoryMB) { $memoryGB * 1024 - $maxMemoryMB } else { $null }
                $valueOrigin = if ($configuration.Origin -and $configuration.Origin.ContainsKey('maxMemoryMB')) { [string]$configuration.Origin['maxMemoryMB'] } else { '' }
            }
            else {
                $value = if ($settings.ContainsKey($setting)) { $settings[$setting] } else { $null }
            }

            $broken = $false
            $ruleText = ''
            $sentence = ''
            switch ($type) {
                'Lock' {
                    $locked = & $read $rule 'value'
                    $ruleText = "Locked to $(& $show $setting $locked)"
                    if ((& $canonical $value) -cne (& $canonical $locked)) {
                        $broken = $true
                        $sentence = "$($item.Origin) locks $label to $(& $show $setting $locked)."
                    }
                }
                'Range' {
                    $min = & $asNumber (& $read $rule 'min')
                    $max = & $asNumber (& $read $rule 'max')
                    $ruleText = if ($setting -ceq 'memoryLeftMB' -and $null -ne $min -and $null -eq $max) { "At least $min MB" }
                    elseif ($null -ne $min -and $null -ne $max) { "Range $min to $max" }
                    elseif ($null -ne $min) { "At least $min" }
                    else { "At most $max" }
                    $number = & $asNumber $value
                    if ($null -ne $number -and (($null -ne $min -and $number -lt $min) -or ($null -ne $max -and $number -gt $max))) {
                        $broken = $true
                        $sentence = if ($setting -ceq 'memoryLeftMB') {
                            "$($item.Origin) leaves at least $min MB for Windows; $($configuration.ComputerName) keeps $number MB with max server memory $($settings['maxMemoryMB']) MB."
                        }
                        else {
                            "$($item.Origin) allows $label $(if ($null -ne $min -and $null -ne $max) { "from $min to $max" } elseif ($null -ne $min) { "of at least $min" } else { "of at most $max" }); the value is $number."
                        }
                    }
                }
                'Required' {
                    $ruleText = 'Required'
                    if (& $isEmpty $value) {
                        $broken = $true
                        $sentence = "$($item.Origin) requires a value for $label."
                    }
                }
                'Forbidden' {
                    $forbidden = @(& $read $rule 'values' | ForEach-Object -Process { [string]$_ })
                    $ruleText = "Forbidden: $(@($forbidden | ForEach-Object -Process { if ($entry.Kind -eq 'Account') { $_ } else { & $show $setting $_ } }) -join ', ')"
                    $present = @(
                        if ($entry.Kind -eq 'Account' -and $value -is [System.Collections.IDictionary]) { [string]$value['type'] }
                        elseif ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) { foreach ($element in $value) { [string]$element } }
                        elseif ($null -ne $value) { [string]$value }
                    )
                    $hits = @($present | Where-Object -FilterScript { $_ -and $_ -in $forbidden })
                    if ($hits.Count -gt 0) {
                        $broken = $true
                        $sentence = "$($item.Origin) forbids $label $(@($hits | ForEach-Object -Process { if ($entry.Kind -eq 'Account') { $_ } else { & $show $setting $_ } }) -join ', ')."
                    }
                }
            }
            if (-not $broken) {
                continue
            }

            $reason = [string](& $read $rule 'reason')
            [pscustomobject]@{
                PSTypeName   = 'SqlWizard.PolicyViolation'
                ComputerName = [string]$configuration.ComputerName
                Setting      = $setting
                Label        = $label
                Step         = [int]$entry.Step
                Type         = $type
                Value        = & $show $setting $value
                ValueOrigin  = $valueOrigin
                Rule         = $ruleText
                RuleOrigin   = $item.Origin
                Reason       = $reason
                Message      = if ($reason) { $reason } else { $sentence }
            }
        }
    }
}
