function Get-SqlWizardAppStepInput {
    <#
    .SYNOPSIS
        Reads the raw input of one wizard step from the fields of the wizard page.

    .DESCRIPTION
        Called from a button handler of the wizard page. Reads every field of
        the step with Get-UDElement and returns the values keyed by field name,
        as Save-SqlWizardAppDraft expects them. The field IDs of the page are
        defined here and nowhere else: wizard-<field> for single fields,
        wizard-node-<index>-<field> for the node rows of step 1,
        wizard-profile-<layer ID> for the profile choice per layer of step 1,
        wizard-volume-<index>-<letter> for the volume table of step 5,
        wizard-feature-<feature> for the feature check boxes of step 3, and
        wizard-tool-<tool> for the optional tools of step 8, and for the
        custom steps of step 9 step9-<step>-on (the tick), step9-<step>-mode,
        and step9-<step>-param-<parameter>.

    .PARAMETER Step
        Wizard step to read: 1 to 6, 8, or 9.

    .PARAMETER NodeCount
        Number of node rows steps 1 and 5 show. Ignored for other steps.

    .PARAMETER VolumeLetter
        Drive letters of the volume table of step 5, one column each.
        Ignored for other steps.

    .PARAMETER ProfileLayerId
        IDs of the profile layers step 1 offers a choice for. Ignored for other steps.

    .PARAMETER CustomStep
        The custom steps step 9 shows a tick for: objects with Name, Id
        (the step version), Selected (whether its mode and parameters are
        shown), Parameters (each with Name and Type), and optionally Mode and
        Values, the stored choice kept for a ticked step whose fields are not
        shown. Ignored for other steps.

    .EXAMPLE
        $raw = Get-SqlWizardAppStepInput -Step 1 -NodeCount 2 -ProfileLayerId $layerIds

        Returns topology, domain, two node records, and the chosen profiles as typed on the page.

    .EXAMPLE
        $raw = Get-SqlWizardAppStepInput -Step 9 -CustomStep $customStepFields

        Returns the custom steps with their tick, mode, and parameter values.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet(1, 2, 3, 4, 5, 6, 8, 9)]
        [int]
        $Step,

        [Parameter()]
        [ValidateRange(0, 64)]
        [int]
        $NodeCount = 0,

        [Parameter()]
        [AllowEmptyCollection()]
        [ValidatePattern('^[A-Za-z]$')]
        [string[]]
        $VolumeLetter = @(),

        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]
        $ProfileLayerId = @(),

        [Parameter()]
        [AllowEmptyCollection()]
        [object[]]
        $CustomStep = @()
    )

    $read = {
        param ($Id, $Property = 'value')
        $element = Get-UDElement -Id $Id
        if ($element -is [System.Collections.IDictionary]) { $element[$Property] } elseif ($element) { $element.$Property }
    }

    $stepInput = @{}
    switch ($Step) {
        1 {
            $stepInput['topology'] = & $read 'wizard-topology'
            $stepInput['domain'] = & $read 'wizard-domain'
            if ($ProfileLayerId.Count -gt 0) {
                $stepInput['profiles'] = @(foreach ($layerId in $ProfileLayerId) {
                        & $read "wizard-profile-$layerId"
                    })
            }
            $stepInput['nodes'] = @(for ($index = 0; $index -lt $NodeCount; $index++) {
                    @{
                        ComputerName = & $read "wizard-node-$index-computerName"
                        MemoryGB     = & $read "wizard-node-$index-memoryGB"
                        LogicalCores = & $read "wizard-node-$index-logicalCores"
                    }
                })
        }
        2 {
            foreach ($name in 'sqlVersion', 'edition', 'mediaPath', 'updatePath', 'productKeySecret') {
                $stepInput[$name] = & $read "wizard-$name"
            }
        }
        3 {
            $stepInput['features'] = @(foreach ($feature in 'Engine', 'Replication', 'FullText') {
                    if (& $read "wizard-feature-$feature" 'checked') {
                        $feature
                    }
                })
            foreach ($name in 'instanceType', 'instanceName', 'collation') {
                $stepInput[$name] = & $read "wizard-$name"
            }
        }
        4 {
            foreach ($name in 'accountType', 'engineAccountName', 'engineAccountSecret', 'agentAccountName', 'agentAccountSecret', 'gmsaOu', 'authenticationMode', 'saSecretName', 'sysadminGroups') {
                $stepInput[$name] = & $read "wizard-$name"
            }
        }
        5 {
            foreach ($name in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
                $stepInput[$name] = & $read "wizard-$name"
            }
            $stepInput['checkAllocationUnit'] = [bool](& $read 'wizard-checkAllocationUnit' 'checked')
            $stepInput['nodeVolumes'] = @(for ($index = 0; $index -lt $NodeCount; $index++) {
                    $row = @{}
                    foreach ($letter in $VolumeLetter) {
                        $row[$letter] = & $read "wizard-volume-$index-$letter"
                    }
                    $row
                })
        }
        6 {
            $stepInput['tcpPort'] = & $read 'wizard-tcpPort'
            $stepInput['tlsThumbprint'] = & $read 'wizard-tlsThumbprint'
            $stepInput['openFirewall'] = [bool](& $read 'wizard-openFirewall' 'checked')
            $stepInput['registerSpn'] = [bool](& $read 'wizard-registerSpn' 'checked')
        }
        8 {
            foreach ($name in 'maxMemoryMB', 'maxDop', 'costThreshold', 'tempDbFileCount', 'tempDbFileSizeMB', 'errorLogCount') {
                $stepInput[$name] = & $read "wizard-$name"
            }
            $stepInput['optionalTools'] = @(foreach ($tool in 'MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit') {
                    if (& $read "wizard-tool-$tool" 'checked') {
                        $tool
                    }
                })
            $stepInput['installSsms'] = [bool](& $read 'wizard-installSsms' 'checked')
        }
        9 {
            $stepInput['customSteps'] = @(foreach ($customStepItem in @($CustomStep | Where-Object -FilterScript { $null -ne $_ })) {
                    $entry = @{
                        stepVersionId  = [string]$customStepItem.Id
                        on             = [bool](& $read "step9-$($customStepItem.Name)-on" 'checked')
                        mode           = $null
                        parameters     = @{}
                        parameterTypes = @{}
                    }
                    # A step ticked just now shows no mode and parameters yet; Save-SqlWizardAppDraft picks the default mode.
                    # A ticked step that cannot be changed now (retired, other topology) keeps its stored mode and values.
                    if (-not $customStepItem.Selected) {
                        $entry['mode'] = $customStepItem.Mode
                        if ($customStepItem.Values -is [System.Collections.IDictionary]) {
                            foreach ($parameter in @($customStepItem.Parameters | Where-Object -FilterScript { $null -ne $_ })) {
                                $entry['parameterTypes'][[string]$parameter.Name] = [string]$parameter.Type
                            }
                            foreach ($name in @($customStepItem.Values.Keys)) {
                                $entry['parameters'][$name] = $customStepItem.Values[$name]
                            }
                        }
                    }
                    else {
                        $entry['mode'] = & $read "step9-$($customStepItem.Name)-mode"
                        foreach ($parameter in @($customStepItem.Parameters | Where-Object -FilterScript { $null -ne $_ })) {
                            $name = [string]$parameter.Name
                            $type = [string]$parameter.Type
                            $entry['parameterTypes'][$name] = $type
                            $entry['parameters'][$name] = if ($type -eq 'bool') { [bool](& $read "step9-$($customStepItem.Name)-param-$name" 'checked') } else { & $read "step9-$($customStepItem.Name)-param-$name" }
                        }
                    }
                    $entry
                })
        }
    }

    $stepInput
}
