function ConvertTo-SqlWizardStepValue {
    <#
    .SYNOPSIS
        Converts the raw form input of one wizard step into typed draft values.

    .DESCRIPTION
        Takes the text, choice, and check box values a wizard page read from its
        fields and returns the values of that step as Test-SqlWizardDefinition
        expects them: trimmed text, whole numbers, lists, and node records. An
        empty field becomes $null, which removes the answer from the draft. A
        number that cannot be read stays text, so validation reports it instead
        of losing the input. Node volumes are entered as "S=40, T=100" (drive
        letter and size in GB; the size is optional). Steps 1, 2, and 3 are
        supported; the keys topology, sqlVersion, and nodes are draft fields,
        every other key is an answer.

    .PARAMETER Step
        Wizard step the input belongs to: 1, 2, or 3.

    .PARAMETER Value
        Raw input of the step, keyed by field name. Step 1 takes topology,
        domain, and nodes (each with ComputerName, MemoryGB, LogicalCores, and
        Volumes); step 2 sqlVersion, edition, mediaPath, updatePath, and
        productKeySecret; step 3 features, instanceType (Default or Named),
        instanceName, and collation.

    .EXAMPLE
        ConvertTo-SqlWizardStepValue -Step 1 -Value @{ domain = ' contoso.com '; nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '32'; Volumes = 'S=40' }) }

        Returns domain 'contoso.com' and one node with MemoryGB 32 and volume S of 40 GB.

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

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Value
    )

    $toText = {
        param ($InputValue)
        if ($null -eq $InputValue) {
            return $null
        }
        $text = ([string]$InputValue).Trim()
        if ($text.Length -eq 0) { $null } else { $text }
    }

    $toInteger = {
        param ($InputValue)
        $text = & $toText $InputValue
        if ($null -eq $text) {
            return $null
        }
        $number = 0
        if ([int]::TryParse($text, [System.Globalization.NumberStyles]::Integer, [cultureinfo]::InvariantCulture, [ref]$number)) { $number } else { $text }
    }

    $result = @{}
    switch ($Step) {
        1 {
            $result['topology'] = & $toText $Value['topology']
            $result['domain'] = & $toText $Value['domain']
            $result['nodes'] = @(foreach ($node in @($Value['nodes'])) {
                    if ($null -eq $node) {
                        continue
                    }
                    $volumes = @(foreach ($entry in @(([string]$node['Volumes']) -split '[,;]')) {
                            $entryText = $entry.Trim()
                            if ($entryText.Length -eq 0) {
                                continue
                            }
                            $letter, $size = $entryText -split '=', 2
                            @{ Letter = $letter.Trim().TrimEnd(':'); SizeGB = & $toInteger $size }
                        })
                    @{
                        ComputerName = & $toText $node['ComputerName']
                        MemoryGB     = & $toInteger $node['MemoryGB']
                        LogicalCores = & $toInteger $node['LogicalCores']
                        Volumes      = $volumes
                    }
                })
        }
        2 {
            $result['sqlVersion'] = & $toText $Value['sqlVersion']
            foreach ($name in 'edition', 'mediaPath', 'updatePath', 'productKeySecret') {
                $result[$name] = & $toText $Value[$name]
            }
        }
        3 {
            $features = if ($Value['features'] -is [string]) { $Value['features'] -split ',' } else { @($Value['features']) }
            $result['features'] = @($features | ForEach-Object -Process { & $toText $_ } | Where-Object -FilterScript { $null -ne $_ })
            $result['instanceName'] = if ((& $toText $Value['instanceType']) -eq 'Default') { 'MSSQLSERVER' } else { & $toText $Value['instanceName'] }
            $result['collation'] = & $toText $Value['collation']
        }
    }

    $result
}
