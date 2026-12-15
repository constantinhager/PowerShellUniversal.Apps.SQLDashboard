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
        letter and size in GB; the size is optional). Steps 1 to 6 and 8 are
        supported; the keys topology, sqlVersion, and nodes are draft fields,
        every other key is an answer. Step 4 applies one account type to both
        services; an empty SQL Agent account takes the Database Engine's.

    .PARAMETER Step
        Wizard step the input belongs to: 1 to 6, or 8.

    .PARAMETER Value
        Raw input of the step, keyed by field name. Step 1 takes topology,
        domain, and nodes (each with ComputerName, MemoryGB, LogicalCores, and
        Volumes); step 2 sqlVersion, edition, mediaPath, updatePath, and
        productKeySecret; step 3 features, instanceType (Default or Named),
        instanceName, and collation; step 4 accountType (Gmsa, DomainUser,
        or Virtual), engineAccountName, engineAccountSecret, agentAccountName,
        agentAccountSecret, authenticationMode, saSecretName, and
        sysadminGroups (a list, or text separated by commas or lines); step 5
        the four paths; step 6 tcpPort, openFirewall, tlsThumbprint, and
        registerSpn; step 8 the six numeric overrides and optionalTools.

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
        [ValidateSet(1, 2, 3, 4, 5, 6, 8)]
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

    $toList = {
        param ($InputValue)
        $items = if ($InputValue -is [string]) { $InputValue -split '[,;\r\n]' } else { @($InputValue) }
        @($items | ForEach-Object -Process { & $toText $_ } | Where-Object -FilterScript { $null -ne $_ })
    }

    $toFlag = {
        param ($InputValue)
        if ($null -eq $InputValue) {
            return $null
        }
        if ($InputValue -is [bool]) {
            return $InputValue
        }
        $text = & $toText $InputValue
        if ($null -eq $text) { $null } elseif ($text -in 'true', '1', 'yes') { $true } elseif ($text -in 'false', '0', 'no') { $false } else { $text }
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
        4 {
            $accountType = & $toText $Value['accountType']
            $engineName = & $toText $Value['engineAccountName']
            $engineSecret = & $toText $Value['engineAccountSecret']
            # One account type for both services; an empty SQL Agent field takes the Database Engine's value.
            $agentName = & $toText $Value['agentAccountName']
            if ($null -eq $agentName) { $agentName = $engineName }
            $agentSecret = & $toText $Value['agentAccountSecret']
            if ($null -eq $agentSecret) { $agentSecret = $engineSecret }

            $newAccount = {
                param ($Name, $Secret)
                switch ($accountType) {
                    'Virtual' { @{ type = 'Virtual' } }
                    'Gmsa' { @{ type = 'Gmsa'; name = $Name } }
                    'DomainUser' { @{ type = 'DomainUser'; name = $Name; secretName = $Secret } }
                    default { $null }
                }
            }
            $result['engineAccount'] = & $newAccount $engineName $engineSecret
            $result['agentAccount'] = & $newAccount $agentName $agentSecret
            $result['authenticationMode'] = & $toText $Value['authenticationMode']
            $result['saSecretName'] = if ($result['authenticationMode'] -eq 'Mixed') { & $toText $Value['saSecretName'] } else { $null }
            $groups = & $toList $Value['sysadminGroups']
            $result['sysadminGroups'] = if ($groups.Count -gt 0) { $groups } else { $null }
        }
        5 {
            foreach ($name in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
                $result[$name] = & $toText $Value[$name]
            }
        }
        6 {
            $result['tcpPort'] = & $toInteger $Value['tcpPort']
            $result['openFirewall'] = & $toFlag $Value['openFirewall']
            $result['tlsThumbprint'] = & $toText $Value['tlsThumbprint']
            $result['registerSpn'] = & $toFlag $Value['registerSpn']
        }
        8 {
            foreach ($name in 'maxMemoryMB', 'maxDop', 'costThreshold', 'tempDbFileCount', 'tempDbFileSizeMB', 'errorLogCount') {
                $result[$name] = & $toInteger $Value[$name]
            }
            $tools = & $toList $Value['optionalTools']
            $result['optionalTools'] = if ($tools.Count -gt 0) { $tools } else { $null }
        }
    }

    $result
}
