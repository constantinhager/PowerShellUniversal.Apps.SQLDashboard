function Get-SqlWizardAppStepInput {
    <#
    .SYNOPSIS
        Reads the raw input of one wizard step from the fields of the wizard page.

    .DESCRIPTION
        Called from a button handler of the wizard page. Reads every field of
        the step with Get-UDElement and returns the values keyed by field name,
        as Save-SqlWizardAppDraft expects them. The field IDs of the page are
        defined here and nowhere else: wizard-<field> for single fields,
        wizard-node-<index>-<field> for the node rows of step 1, and
        wizard-feature-<feature> for the feature check boxes of step 3.

    .PARAMETER Step
        Wizard step to read: 1, 2, or 3.

    .PARAMETER NodeCount
        Number of node rows step 1 shows. Ignored for other steps.

    .EXAMPLE
        $raw = Get-SqlWizardAppStepInput -Step 1 -NodeCount 2

        Returns topology, domain, and two node records as typed on the page.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet(1, 2, 3)]
        [int]
        $Step,

        [Parameter()]
        [ValidateRange(0, 64)]
        [int]
        $NodeCount = 0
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
            $stepInput['nodes'] = @(for ($index = 0; $index -lt $NodeCount; $index++) {
                    @{
                        ComputerName = & $read "wizard-node-$index-computerName"
                        MemoryGB     = & $read "wizard-node-$index-memoryGB"
                        LogicalCores = & $read "wizard-node-$index-logicalCores"
                        Volumes      = & $read "wizard-node-$index-volumes"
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
    }

    $stepInput
}
