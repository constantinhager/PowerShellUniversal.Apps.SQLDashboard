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
        of losing the input. Node memory accepts a unit, so "4096 MB" is read
        as 4 GB. Node volumes come from the volume table of step 5: one row
        per node, drive letter to size in GB; an empty size leaves the volume
        out. Steps 1 to 6, 8, and 9 are supported; the keys topology,
        sqlVersion, nodes, nodeVolumes, and profiles are draft fields, every
        other key is an answer. Profiles are the chosen profile IDs, one per
        layer; (none) and empty choices are left out. Step 9 returns customSteps, the
        ticked steps with their mode and typed parameter values. Step 4 applies one account type to both services; an
        empty SQL Agent account takes the Database Engine's.

    .PARAMETER Step
        Wizard step the input belongs to: 1 to 6, 8, or 9.

    .PARAMETER Value
        Raw input of the step, keyed by field name. Step 1 takes topology,
        domain, nodes (each with ComputerName, MemoryGB, and LogicalCores),
        and optionally profiles (the chosen profile IDs); step 2 sqlVersion, edition, mediaPath, updatePath, and
        productKeySecret; step 3 features, instanceType (Default or Named),
        instanceName, and collation; step 4 accountType (Gmsa, DomainUser,
        or Virtual), engineAccountName, engineAccountSecret, agentAccountName,
        agentAccountSecret, gmsaOu, authenticationMode, saSecretName, and
        sysadminGroups (a list, or text separated by commas or lines); step 5
        the four paths and optionally checkAllocationUnit and nodeVolumes; step 6 tcpPort,
        openFirewall, tlsThumbprint, and registerSpn; step 8 the six numeric
        overrides, optionalTools, and installSsms; step 9 customSteps, a
        list of stepVersionId, on, mode, parameters (raw values by name), and
        parameterTypes (string, string[], int, or bool by name).

    .EXAMPLE
        ConvertTo-SqlWizardStepValue -Step 1 -Value @{ domain = ' contoso.com '; nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '4096 MB' }) }

        Returns domain 'contoso.com' and one node with MemoryGB 4.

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

    $toMemoryGB = {
        param ($InputValue)
        $text = & $toText $InputValue
        if ($null -eq $text -or $text -notmatch '^(?<amount>\d+)\s*(?<unit>GB|MB)$') {
            return (& $toInteger $text)
        }
        $amount = [long]$Matches['amount']
        if ($Matches['unit'] -eq 'MB') { [int][Math]::Round($amount / 1024) } else { [int]$amount }
    }

    $result = @{}
    switch ($Step) {
        1 {
            $result['topology'] = & $toText $Value['topology']
            $result['domain'] = & $toText $Value['domain']
            if ($Value.Contains('profiles')) {
                $result['profiles'] = @(foreach ($profileId in @($Value['profiles'])) {
                        $text = & $toText $profileId
                        if ($text -and $text -ne '(none)') {
                            $text
                        }
                    })
            }
            # Volumes belong to step 5; Save-SqlWizardAppDraft keeps them for nodes that stay.
            $result['nodes'] = @(foreach ($node in @($Value['nodes'])) {
                    if ($null -eq $node) {
                        continue
                    }
                    @{
                        ComputerName = & $toText $node['ComputerName']
                        MemoryGB     = & $toMemoryGB $node['MemoryGB']
                        LogicalCores = & $toInteger $node['LogicalCores']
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
            # A named instance without a name keeps an empty name, so the choice stays and validation asks for the name.
            $instanceType = & $toText $Value['instanceType']
            $result['instanceName'] = switch ($instanceType) {
                'Default' { 'MSSQLSERVER' }
                'Named' { $typed = & $toText $Value['instanceName']; if ($null -eq $typed -or $typed -eq 'MSSQLSERVER') { '' } else { $typed } }
                default { & $toText $Value['instanceName'] }
            }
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
            # Only a gMSA is created by the package, so only a gMSA keeps the OU it goes to.
            $result['gmsaOu'] = if ($accountType -eq 'Gmsa') { & $toText $Value['gmsaOu'] } else { $null }
            $result['authenticationMode'] = & $toText $Value['authenticationMode']
            $result['saSecretName'] = if ($result['authenticationMode'] -eq 'Mixed') { & $toText $Value['saSecretName'] } else { $null }
            $groups = & $toList $Value['sysadminGroups']
            $result['sysadminGroups'] = if ($groups.Count -gt 0) { $groups } else { $null }
        }
        5 {
            foreach ($name in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
                $result[$name] = & $toText $Value[$name]
            }
            if ($Value.Contains('checkAllocationUnit')) {
                $result['checkAllocationUnit'] = & $toFlag $Value['checkAllocationUnit']
            }
            if ($Value.Contains('nodeVolumes')) {
                # One table row per node: drive letter to size in GB; an empty size leaves the volume out.
                $result['nodeVolumes'] = @(foreach ($row in @($Value['nodeVolumes'])) {
                        , @(foreach ($letter in @($row.Keys | Sort-Object)) {
                                $size = & $toInteger $row[$letter]
                                if ($null -ne $size) {
                                    @{ Letter = ([string]$letter).Trim().TrimEnd(':').ToUpperInvariant(); SizeGB = $size }
                                }
                            })
                    })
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
            if ($Value.Contains('installSsms')) {
                $result['installSsms'] = & $toFlag $Value['installSsms']
            }
        }
        9 {
            # Only ticked steps are kept; an empty parameter is left out, so the step uses its own default.
            $result['customSteps'] = @(foreach ($entry in @($Value['customSteps'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                    $on = & $toFlag $entry['on']
                    $stepVersionId = & $toText $entry['stepVersionId']
                    if ($on -ne $true -or -not $stepVersionId) {
                        continue
                    }
                    $types = if ($entry['parameterTypes'] -is [System.Collections.IDictionary]) { $entry['parameterTypes'] } else { @{} }
                    $rawParameters = if ($entry['parameters'] -is [System.Collections.IDictionary]) { $entry['parameters'] } else { @{} }
                    $parameters = @{}
                    foreach ($name in @($rawParameters.Keys)) {
                        $converted = switch ([string]$types[$name]) {
                            'string[]' { $list = & $toList $rawParameters[$name]; if ($list.Count -gt 0) { ,[string[]]$list } }
                            'int' { & $toInteger $rawParameters[$name] }
                            'bool' { & $toFlag $rawParameters[$name] }
                            default { & $toText $rawParameters[$name] }
                        }
                        if ($null -ne $converted) {
                            $parameters[$name] = $converted
                        }
                    }
                    @{
                        stepVersionId = $stepVersionId
                        mode          = & $toText $entry['mode']
                        parameters    = $parameters
                    }
                })
        }
    }

    $result
}
