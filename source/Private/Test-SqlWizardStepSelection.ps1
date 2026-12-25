function Test-SqlWizardStepSelection {
    <#
    .SYNOPSIS
        Checks the custom steps a definition chose in wizard step 9.

    .DESCRIPTION
        Returns one validation error per problem, all under step 9: a version
        the library no longer holds, or that is retired or turned off for the
        customer (phase 2 plan P40); a step that does not fit the topology; a
        mode the step does not offer; a required parameter without a value; a
        value of the wrong type or a parameter the step does not have; two
        versions of the same step; a custom step another chosen step depends
        on but that is not chosen, or that runs after it; and a dependency
        cycle (P39). No output means the choice is valid.

    .PARAMETER Choice
        The step choices from Get-SqlWizardStepChoice for the definition, with
        the chosen steps marked Selected.

    .EXAMPLE
        Test-SqlWizardStepSelection -Choice (Get-SqlWizardStepChoice -Context $context -CustomerId $customerId -Topology Standalone -Selected $customSteps)

        Lists what keeps the chosen custom steps from being saved.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Choice
    )

    $newError = {
        param ([string]$Field, [string]$Message)
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ValidationError'
            Step       = 9
            Field      = $Field
            Message    = $Message
        }
    }
    $customSteps = @($Choice | Where-Object -FilterScript { -not $_.BuiltIn })
    $selected = @($customSteps | Where-Object -FilterScript { $_.Selected })
    $selectedNames = @($selected | ForEach-Object -Process { [string]$_.Name })
    $builtInNames = @($Choice | Where-Object -FilterScript { $_.BuiltIn } | ForEach-Object -Process { [string]$_.Name })
    $libraryNames = @($customSteps | ForEach-Object -Process { [string]$_.Name })

    foreach ($duplicate in @($selected | Group-Object -Property Name | Where-Object -Property Count -GT 1)) {
        & $newError $duplicate.Name "Versions $(@($duplicate.Group.Version) -join ' and ') are both chosen; keep one."
    }

    foreach ($step in $selected) {
        if (-not $step.Choosable -or -not $step.Applicable) {
            & $newError $step.Name "$($step.Reason) Untick the step$(if ($step.NewerVersion) { " or use version $($step.NewerVersion)" })."
            continue
        }
        if ($step.Mode -cnotin @($step.ExecutionModes)) {
            if ($step.PSObject.Properties['ModeLocked'] -and $step.ModeLocked) {
                & $newError $step.Name "The profile $($step.ModeOrigin) sets the team $($step.OwnerTeam) to $($step.Mode), and the step offers only $(@($step.ExecutionModes) -join ', '). Untick the step, or change the mode in the profile."
            }
            else {
                & $newError $step.Name "The step offers the modes $(@($step.ExecutionModes) -join ', '), not '$($step.Mode)'."
            }
        }
        $values = if ($step.Values -is [System.Collections.IDictionary]) { $step.Values } else { @{} }
        $definitions = @($step.Parameters | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })
        foreach ($name in @($values.Keys)) {
            if (-not ($definitions | Where-Object -FilterScript { $_['Name'] -ceq $name })) {
                & $newError $step.Name "The step has no parameter '$name'."
            }
        }
        foreach ($definition in $definitions) {
            $name = [string]$definition['Name']
            $label = if ($definition['Label']) { [string]$definition['Label'] } else { $name }
            $value = $values[$name]
            $empty = $null -eq $value -or ($value -is [string] -and $value.Length -eq 0) -or ($value -is [array] -and $value.Count -eq 0)
            if ($empty) {
                if ($definition['Required']) {
                    & $newError $step.Name "$label is required."
                }
                continue
            }
            $typeFits = switch ([string]$definition['Type']) {
                'string' { $value -is [string] }
                'string[]' { @($value | Where-Object -FilterScript { $_ -isnot [string] }).Count -eq 0 }
                'int' { $value -is [int] -or $value -is [long] }
                'bool' { $value -is [bool] }
                default { $false }
            }
            if (-not $typeFits) {
                $expected = switch ([string]$definition['Type']) { 'int' { 'a whole number' } 'bool' { 'yes or no' } 'string[]' { 'a list of texts' } default { 'a text' } }
                & $newError $step.Name "$label must be $expected."
            }
        }
        foreach ($dependency in @($step.DependsOn | Where-Object -FilterScript { $_ })) {
            if ($dependency -in $builtInNames -or $dependency -in $selectedNames) {
                continue
            }
            $hint = if ($dependency -in $libraryNames) { 'tick it as well' } else { 'the customer has not enabled it' }
            & $newError $step.Name "The step needs $dependency; $hint."
        }
    }

    # A dependency runs first: phase, then Order, then name decide the run order (P39), so a cycle cannot run.
    $byName = @{}
    foreach ($step in $selected) {
        $byName[[string]$step.Name] = $step
    }
    $cycles = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($step in $selected) {
        $path = [System.Collections.Generic.List[string]]@([string]$step.Name)
        $walk = {
            param ([string]$Name)
            foreach ($next in @($byName[$Name].DependsOn | Where-Object -FilterScript { $byName.ContainsKey([string]$_) })) {
                if ($next -eq $path[0]) {
                    $members = @($path) + $next
                    $rotation = @($path | Sort-Object)[0]
                    if ($cycles.Add($rotation + ':' + ((@($path | Sort-Object)) -join ','))) {
                        & $newError $path[0] "The steps depend on each other in a cycle: $($members -join ' -> '). Untick one of them."
                    }
                }
                elseif ($next -notin $path -and $path.Count -lt 64) {
                    $path.Add([string]$next)
                    & $walk $next
                    $path.RemoveAt($path.Count - 1)
                }
            }
        }
        & $walk ([string]$step.Name)
        if ($cycles.Count -gt 0) {
            continue
        }
        foreach ($dependency in @($step.DependsOn | Where-Object -FilterScript { $byName.ContainsKey([string]$_) })) {
            $needed = $byName[[string]$dependency]
            $runsAfter = $needed.PhaseIndex -gt $step.PhaseIndex -or ($needed.PhaseIndex -eq $step.PhaseIndex -and ($needed.Order -gt $step.Order -or ($needed.Order -eq $step.Order -and [string]$needed.Name -gt [string]$step.Name)))
            if ($runsAfter) {
                & $newError $step.Name "The step needs $dependency, which runs after it ($($needed.Phase) $($needed.Order)); a step it depends on must run first."
            }
        }
    }
}
