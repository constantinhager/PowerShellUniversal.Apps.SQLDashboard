New-UDPage -Name 'Wizard' -Url '/wizard/:definitionId' -Content {
    # Steps of phase 1; 7 and 9 follow in later phases and keep their numbers. Ready marks the steps built so far.
    $wizardSteps = @(
        @{ Number = 1; Label = 'Topology'; Ready = $true }
        @{ Number = 2; Label = 'Media'; Ready = $true }
        @{ Number = 3; Label = 'Features'; Ready = $true }
        @{ Number = 4; Label = 'Accounts'; Ready = $true }
        @{ Number = 5; Label = 'Storage'; Ready = $true }
        @{ Number = 6; Label = 'Network'; Ready = $true }
        @{ Number = 8; Label = 'Configuration'; Ready = $true }
        @{ Number = 10; Label = 'Review'; Ready = $false }
        @{ Number = 11; Label = 'Generate'; Ready = $false }
    )
    $lastReadyStep = 8

    try {
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId
    }
    catch {
        New-UDAlert -Severity 'error' -Text "The install definition cannot be opened: $($_.Exception.Message)"
        return
    }

    if (-not $Session:SqlWizardStep) {
        $Session:SqlWizardStep = @{}
    }
    if (-not $Session:SqlWizardErrors) {
        $Session:SqlWizardErrors = @{}
    }
    $Session:SqlWizardStep[$DefinitionId] = [Math]::Min($state.CurrentStep, $lastReadyStep)
    $Session:SqlWizardErrors[$DefinitionId] = @()

    New-UDCard -Content {
        New-UDTypography -Text "Definition: $($state.Definition.Name)" -Variant 'h5'
        $versionText = if ($state.Definition.LatestVersion -gt 0) { "v$($state.Definition.LatestVersion) saved" } else { 'not saved yet' }
        New-UDTypography -Text "Customer $($state.Definition.CustomerName)  |  $versionText  |  Topology: $($state.Topology)  |  Your permission: $($state.Permission)" -Variant 'body2' -Sx @{ color = 'text.secondary' }
        if ($state.Permission -ne 'Author') {
            New-UDAlert -Severity 'info' -Text 'You can view this definition. Only an Author of the customer can change it.'
        }
    }

    New-UDDynamic -Id 'wizardBody' -Content {
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId
        $isAuthor = $state.Permission -eq 'Author'
        $current = $Session:SqlWizardStep[$DefinitionId]
        $nodeCount = [Math]::Max(1, @($state.Nodes).Count)
        $errors = @($Session:SqlWizardErrors[$DefinitionId])

        # Columns of the volume table of step 5: the drives of the paths and of the volumes entered so far.
        $pathLetters = foreach ($pathField in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
            if ([string]$state.Answers[$pathField] -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
        }
        $nodeLetters = @($state.Nodes | ForEach-Object -Process { $_['Volumes'] } | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_['Letter']).ToUpperInvariant() })
        $volumeLetters = @(@($pathLetters) + $nodeLetters | Where-Object -FilterScript { $_ -match '^[A-Z]$' } | Sort-Object -Unique)

        New-UDCard -Content {
            New-UDStack -Direction 'row' -Spacing 1 -Children {
                foreach ($wizardStep in $wizardSteps) {
                    $target = $wizardStep.Number
                    $label = "$($wizardStep.Number)  $($wizardStep.Label)"
                    if (-not $wizardStep.Ready) {
                        New-UDChip -Label $label -Variant 'outlined' -Size 'small'
                    }
                    elseif ($target -eq $current) {
                        New-UDChip -Label $label -Color 'primary' -Size 'small'
                    }
                    else {
                        New-UDChip -Label $label -Variant 'outlined' -Color 'primary' -Size 'small' -OnClick {
                            if ($isAuthor) {
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep $target -Confirm:$false
                            }
                            $Session:SqlWizardStep[$DefinitionId] = $target
                            $Session:SqlWizardErrors[$DefinitionId] = @()
                            Sync-UDElement -Id 'wizardBody'
                        }
                    }
                }
            }
        }

        New-UDCard -Content {
            if ($errors.Count -gt 0) {
                New-UDAlert -Severity 'warning' -Title 'Please check these fields' -Children {
                    foreach ($validationError in $errors) {
                        New-UDTypography -Text "$($validationError.Field): $($validationError.Message)" -Variant 'body2'
                    }
                }
            }

            switch ($current) {
                1 {
                    New-UDTypography -Text '1  Topology and nodes' -Variant 'h6' -GutterBottom
                    New-UDRadioGroup -Id 'wizard-topology' -Label 'Topology' -Value $(if ($state.Topology) { $state.Topology } else { 'Standalone' }) -Disabled:(-not $isAuthor) -Children {
                        New-UDRadio -Label 'Standalone: one or more independent servers' -Value 'Standalone'
                        New-UDRadio -Label 'FCI: shared storage or S2D (phase 3)' -Value 'FCI' -Disabled
                        New-UDRadio -Label 'Availability group (phase 3)' -Value 'AG' -Disabled
                        New-UDRadio -Label 'AG on FCI (phase 3)' -Value 'AGOnFCI' -Disabled
                    }
                    New-UDTextbox -Id 'wizard-domain' -Label 'Domain' -HelperText 'DNS domain of the nodes, for example contoso.com' -Value $state.Answers['domain'] -FullWidth -Disabled:(-not $isAuthor)

                    New-UDTypography -Text 'Nodes' -Variant 'subtitle1' -Sx @{ mt = 2 }
                    New-UDTypography -Text 'Memory and cores are optional; step 8 computes its defaults from them, and the install recomputes them from the real hardware. Look up reads them over WinRM when the PSU host can reach the node; nothing is changed on it. Volumes follow on step 5.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                    $largeMemoryNodes = @($state.Nodes | Where-Object -FilterScript { ($_['MemoryGB'] -is [int] -or $_['MemoryGB'] -is [long]) -and $_['MemoryGB'] -ge 1024 })
                    if ($largeMemoryNodes) {
                        New-UDAlert -Severity 'warning' -Text "Memory is entered in GB: $(@($largeMemoryNodes | ForEach-Object -Process { "$($_['ComputerName']) has $($_['MemoryGB']) GB" }) -join ', '). If you meant MB, enter for example 4096 MB or 4."
                    }
                    for ($index = 0; $index -lt $nodeCount; $index++) {
                        $node = if ($index -lt @($state.Nodes).Count) { @($state.Nodes)[$index] } else { @{} }
                        $nodeIndex = $index
                        New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                            New-UDTextbox -Id "wizard-node-$index-computerName" -Label 'Computer name' -HelperText 'NetBIOS name' -Value $node['ComputerName'] -Disabled:(-not $isAuthor)
                            New-UDTextbox -Id "wizard-node-$index-memoryGB" -Label 'Memory (GB)' -HelperText 'For example 32, or 4096 MB' -Value $(if ($null -ne $node['MemoryGB']) { [string]$node['MemoryGB'] }) -Disabled:(-not $isAuthor)
                            New-UDTextbox -Id "wizard-node-$index-logicalCores" -Label 'Logical cores' -HelperText 'For example 8' -Value $(if ($null -ne $node['LogicalCores']) { [string]$node['LogicalCores'] }) -Disabled:(-not $isAuthor)
                            if ($isAuthor) {
                                New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                    $computerName = (Get-UDElement -Id "wizard-node-$nodeIndex-computerName").value
                                    $domain = (Get-UDElement -Id 'wizard-domain').value
                                    try {
                                        $facts = Get-SqlWizardAppNodeFact -ComputerName $computerName -Domain $domain
                                        Set-UDElement -Id "wizard-node-$nodeIndex-memoryGB" -Properties @{ value = [string]$facts.MemoryGB }
                                        Set-UDElement -Id "wizard-node-$nodeIndex-logicalCores" -Properties @{ value = [string]$facts.LogicalCores }
                                        Show-UDToast -Message "$computerName is reachable: $($facts.OperatingSystem), $($facts.MemoryGB) GB, $($facts.LogicalCores) cores. Save the draft to keep the values."
                                    }
                                    catch {
                                        Show-UDToast -Message $_.Exception.Message -Duration 10000
                                    }
                                }
                                if ($nodeCount -gt 1) {
                                    New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                                        $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount
                                        $stepInput['nodes'] = @(for ($other = 0; $other -lt $nodeCount; $other++) { if ($other -ne $nodeIndex) { $stepInput['nodes'][$other] } })
                                        $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $stepInput -CurrentStep 1 -Confirm:$false
                                        Sync-UDElement -Id 'wizardBody'
                                    }
                                }
                            }
                        }
                    }
                    if ($isAuthor) {
                        New-UDButton -Text '+ Add node' -Variant 'text' -OnClick {
                            $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount $nodeCount
                            $stepInput['nodes'] = @($stepInput['nodes']) + @(@{})
                            $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 1 -Value $stepInput -CurrentStep 1 -Confirm:$false
                            Sync-UDElement -Id 'wizardBody'
                        }
                    }
                }
                2 {
                    New-UDTypography -Text '2  Version and media' -Variant 'h6' -GutterBottom
                    $versions = @(Get-SqlWizardAppSqlVersion | Sort-Object -Property Version -Descending)
                    if ($state.SqlVersion -and $state.SqlVersion -notin $versions.Version) {
                        New-UDAlert -Severity 'warning' -Text "SQL Server $($state.SqlVersion) is no longer offered. Choose another version."
                    }
                    New-UDRadioGroup -Id 'wizard-sqlVersion' -Label 'SQL Server version' -Value $state.SqlVersion -Disabled:(-not $isAuthor) -Children {
                        foreach ($version in $versions) {
                            $note = if ($version.EndOfSupportWarning) { ' - extended support ends within 12 months' } else { '' }
                            New-UDRadio -Label "$($version.Name) (extended support until $($version.ExtendedEnd.ToString('yyyy-MM-dd')))$note" -Value $version.Version
                        }
                    }
                    New-UDTypography -Text 'Versions past extended support are not offered.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 2 }
                    New-UDSelect -Id 'wizard-edition' -Label 'Edition' -DefaultValue $state.Answers['edition'] -FullWidth -Disabled:(-not $isAuthor) -Option {
                        foreach ($edition in 'Developer', 'Express', 'Evaluation', 'Standard', 'Enterprise') {
                            New-UDSelectOption -Name $edition -Value $edition
                        }
                    }
                    New-UDTextbox -Id 'wizard-mediaPath' -Label 'Setup media' -HelperText 'UNC path of the extracted setup media, for example \\fileserver\media\SQL2022' -Value $state.Answers['mediaPath'] -FullWidth -Disabled:(-not $isAuthor)
                    New-UDTextbox -Id 'wizard-updatePath' -Label 'Cumulative update (optional)' -HelperText 'UNC path of the folder with the cumulative update' -Value $state.Answers['updatePath'] -FullWidth -Disabled:(-not $isAuthor)
                    New-UDTextbox -Id 'wizard-productKeySecret' -Label 'Product key secret (optional)' -HelperText 'Name of the secret that holds the product key on the run host, never the key itself' -Value $state.Answers['productKeySecret'] -FullWidth -Disabled:(-not $isAuthor)
                }
                3 {
                    New-UDTypography -Text '3  Features and instance' -Variant 'h6' -GutterBottom
                    $features = @($state.Answers['features'])
                    New-UDTypography -Text 'Features' -Variant 'subtitle1'
                    New-UDCheckBox -Id 'wizard-feature-Engine' -Label 'Database Engine (required)' -Checked $true -Disabled
                    New-UDCheckBox -Id 'wizard-feature-Replication' -Label 'Replication' -Checked ('Replication' -in $features) -Disabled:(-not $isAuthor)
                    New-UDCheckBox -Id 'wizard-feature-FullText' -Label 'Full-Text Search' -Checked ('FullText' -in $features) -Disabled:(-not $isAuthor)

                    $instanceName = $state.Answers['instanceName']
                    $isDefault = [string]::IsNullOrEmpty($instanceName) -or $instanceName -eq 'MSSQLSERVER'
                    New-UDRadioGroup -Id 'wizard-instanceType' -Label 'Instance' -Value $(if ($isDefault) { 'Default' } else { 'Named' }) -Disabled:(-not $isAuthor) -Children {
                        New-UDRadio -Label 'Default instance (MSSQLSERVER)' -Value 'Default'
                        New-UDRadio -Label 'Named instance' -Value 'Named'
                    }
                    New-UDTextbox -Id 'wizard-instanceName' -Label 'Instance name' -HelperText 'Used for a named instance only' -Value $(if (-not $isDefault) { $instanceName }) -FullWidth -Disabled:(-not $isAuthor)
                    New-UDTextbox -Id 'wizard-collation' -Label 'Collation' -Value $state.Answers['collation'] -FullWidth -Disabled:(-not $isAuthor)
                }
                4 {
                    New-UDTypography -Text '4  Service accounts and security' -Variant 'h6' -GutterBottom
                    $engineAccount = $state.Answers['engineAccount']
                    $agentAccount = $state.Answers['agentAccount']
                    $accountType = if ($engineAccount -is [System.Collections.IDictionary] -and $engineAccount['type']) { $engineAccount['type'] } else { 'Gmsa' }
                    New-UDRadioGroup -Id 'wizard-accountType' -Label 'Account type for the Database Engine and SQL Server Agent' -Value $accountType -Disabled:(-not $isAuthor) -Children {
                        New-UDRadio -Label 'gMSA (default): no password to manage; the gMSA must exist already' -Value 'Gmsa'
                        New-UDRadio -Label 'Domain user: the password comes from a secret on the run host' -Value 'DomainUser'
                        New-UDRadio -Label 'Virtual accounts (NT Service\...): standalone only, no AD objects needed' -Value 'Virtual'
                    }
                    New-UDTypography -Text 'LocalSystem and Network Service are not offered. For virtual accounts the account names below are ignored.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 1 }
                    New-UDStack -Direction 'row' -Spacing 2 -Children {
                        New-UDTextbox -Id 'wizard-engineAccountName' -Label 'Database Engine account' -HelperText 'gMSA: DOMAIN\name$  -  domain user: DOMAIN\user' -Value $(if ($engineAccount -is [System.Collections.IDictionary]) { $engineAccount['name'] }) -FullWidth -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-engineAccountSecret' -Label 'Password secret (domain user)' -HelperText 'Name of the secret on the run host, never the password' -Value $(if ($engineAccount -is [System.Collections.IDictionary]) { $engineAccount['secretName'] }) -FullWidth -Disabled:(-not $isAuthor)
                    }
                    New-UDStack -Direction 'row' -Spacing 2 -Children {
                        New-UDTextbox -Id 'wizard-agentAccountName' -Label 'SQL Server Agent account' -HelperText 'Empty: same as the Database Engine; Express has no Agent' -Value $(if ($agentAccount -is [System.Collections.IDictionary] -and $agentAccount['name'] -ne $engineAccount['name']) { $agentAccount['name'] }) -FullWidth -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-agentAccountSecret' -Label 'Agent password secret (domain user)' -HelperText 'Empty: same as the Database Engine' -Value $(if ($agentAccount -is [System.Collections.IDictionary] -and $agentAccount['secretName'] -ne $engineAccount['secretName']) { $agentAccount['secretName'] }) -FullWidth -Disabled:(-not $isAuthor)
                    }
                    New-UDRadioGroup -Id 'wizard-authenticationMode' -Label 'Authentication' -Value $(if ($state.Answers['authenticationMode']) { $state.Answers['authenticationMode'] } else { 'Windows' }) -Disabled:(-not $isAuthor) -Children {
                        New-UDRadio -Label 'Windows authentication' -Value 'Windows'
                        New-UDRadio -Label 'Mixed mode (Windows and SQL Server logins)' -Value 'Mixed'
                    }
                    New-UDTextbox -Id 'wizard-saSecretName' -Label 'sa password secret (mixed mode)' -HelperText 'Name of the secret that holds the sa password on the run host' -Value $state.Answers['saSecretName'] -FullWidth -Disabled:(-not $isAuthor)
                    New-UDTextbox -Id 'wizard-sysadminGroups' -Label 'sysadmin groups' -HelperText 'One or more Windows groups, DOMAIN\group, separated by commas' -Value (@($state.Answers['sysadminGroups'] | Where-Object -FilterScript { $_ }) -join ', ') -FullWidth -Disabled:(-not $isAuthor)
                }
                5 {
                    New-UDTypography -Text '5  Storage layout' -Variant 'h6' -GutterBottom
                    New-UDTypography -Text 'Paths' -Variant 'subtitle1'
                    foreach ($pathField in @(
                            @{ Name = 'dataPath'; Label = 'Data'; Example = 'D:\MSSQL\Data' }
                            @{ Name = 'logPath'; Label = 'Log'; Example = 'L:\MSSQL\Log' }
                            @{ Name = 'tempDbPath'; Label = 'TempDB'; Example = 'T:\MSSQL\TempDB' }
                            @{ Name = 'backupPath'; Label = 'Backup'; Example = 'B:\MSSQL\Backup' }
                        )) {
                        $pathId = "wizard-$($pathField.Name)"
                        New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                            New-UDTypography -Text $pathField.Label -Style @{ width = '90px' }
                            # A path on a new drive adds a column to the volume table below.
                            New-UDTextbox -Id $pathId -Label "$($pathField.Label) path" -HelperText "Local path on every node, for example $($pathField.Example)" -Value $state.Answers[$pathField.Name] -FullWidth -Disabled:(-not $isAuthor) -OnBlur {
                                if (-not $isAuthor) {
                                    return
                                }
                                $path = [string](Get-UDElement -Id $pathId).value
                                if ($path -match '^([A-Za-z]):' -and $Matches[1].ToUpperInvariant() -notin $volumeLetters) {
                                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 5 -Value (Get-SqlWizardAppStepInput -Step 5 -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep 5 -Confirm:$false
                                    Sync-UDElement -Id 'wizardBody'
                                }
                            }
                        }
                    }

                    New-UDCheckBox -Id 'wizard-checkAllocationUnit' -Label 'Check that the data, log, and TempDB volumes use the 64 KB allocation unit (PreInstall step; it warns and never formats a volume)' -Checked $(if ($null -ne $state.Answers['checkAllocationUnit']) { [bool]$state.Answers['checkAllocationUnit'] } else { $true }) -Disabled:(-not $isAuthor)

                    New-UDTypography -Text 'Volume check per node' -Variant 'subtitle1' -Sx @{ mt = 2 }
                    New-UDTypography -Text 'Size in GB of each drive the paths use, per node. Look up reads them over WinRM. A node with sizes must have every drive of the paths; a node without any size is not checked. Nothing is changed on the nodes.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 1 }
                    if ($volumeLetters.Count -eq 0) {
                        New-UDAlert -Severity 'info' -Text 'Enter the paths first: the table gets one column per drive they use.'
                    }
                    else {
                        New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                            New-UDTypography -Text 'Node' -FontWeight 'bold' -Style @{ width = '160px' }
                            foreach ($letter in $volumeLetters) {
                                New-UDTypography -Text "$($letter):" -FontWeight 'bold' -Style @{ width = '120px' }
                            }
                        }
                        for ($index = 0; $index -lt @($state.Nodes).Count; $index++) {
                            $node = @($state.Nodes)[$index]
                            $nodeIndex = $index
                            New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                                New-UDTypography -Text $node['ComputerName'] -Style @{ width = '160px' }
                                foreach ($letter in $volumeLetters) {
                                    $volume = @($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ -and ([string]$_['Letter']).ToUpperInvariant() -eq $letter }) | Select-Object -First 1
                                    New-UDTextbox -Id "wizard-volume-$index-$letter" -Label 'GB' -Value $(if ($volume -and $null -ne $volume['SizeGB']) { [string]$volume['SizeGB'] }) -Style @{ width = '120px' } -Disabled:(-not $isAuthor)
                                }
                                if ($isAuthor) {
                                    New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                        try {
                                            $facts = Get-SqlWizardAppNodeFact -ComputerName $node['ComputerName'] -Domain $state.Answers['domain']
                                            $missing = foreach ($letter in $volumeLetters) {
                                                $found = @($facts.Volumes | Where-Object -FilterScript { $_.Letter -eq $letter }) | Select-Object -First 1
                                                if ($found) {
                                                    Set-UDElement -Id "wizard-volume-$nodeIndex-$letter" -Properties @{ value = [string]$found.SizeGB }
                                                }
                                                else {
                                                    "$($letter):"
                                                }
                                            }
                                            $allocation = @($facts.Volumes | Where-Object -FilterScript { $_.Letter -in $volumeLetters -and $_.AllocationUnitKB } | ForEach-Object -Process { "$($_.Letter): $($_.AllocationUnitKB) KB" }) -join ', '
                                            $message = if ($missing) { "$($node['ComputerName']) has no drive $($missing -join ', ')." } else { "Read the volumes of $($node['ComputerName'])." }
                                            if ($allocation) { $message += " Allocation unit: $allocation." }
                                            Show-UDToast -Message "$message Save the draft to keep the sizes."
                                        }
                                        catch {
                                            Show-UDToast -Message $_.Exception.Message -Duration 10000
                                        }
                                    }
                                }
                            }
                        }
                        if (@($state.Nodes).Count -eq 0) {
                            New-UDAlert -Severity 'info' -Text 'Add the nodes on step 1 first.'
                        }
                    }
                }
                6 {
                    New-UDTypography -Text '6  Network' -Variant 'h6' -GutterBottom
                    New-UDTextbox -Id 'wizard-tcpPort' -Label 'TCP port (static)' -HelperText '1024 to 65535; not 1434, 5985, or 5986' -Value $(if ($null -ne $state.Answers['tcpPort']) { [string]$state.Answers['tcpPort'] } else { '1433' }) -Disabled:(-not $isAuthor)
                    New-UDCheckBox -Id 'wizard-openFirewall' -Label 'Create a Windows firewall rule for the port' -Checked $(if ($null -ne $state.Answers['openFirewall']) { [bool]$state.Answers['openFirewall'] } else { $true }) -Disabled:(-not $isAuthor)
                    New-UDCheckBox -Id 'wizard-registerSpn' -Label 'Register the SPNs (where the deploy identity has the rights; otherwise the run reports the missing SPN)' -Checked $(if ($null -ne $state.Answers['registerSpn']) { [bool]$state.Answers['registerSpn'] } else { $true }) -Disabled:(-not $isAuthor)
                    New-UDTextbox -Id 'wizard-tlsThumbprint' -Label 'TLS certificate thumbprint (optional)' -HelperText 'Certificate in the machine store of every node; empty: no certificate is set' -Value $state.Answers['tlsThumbprint'] -FullWidth -Disabled:(-not $isAuthor)
                }
                8 {
                    New-UDTypography -Text '8  Instance configuration' -Variant 'h6' -GutterBottom
                    New-UDTypography -Text 'Leave a field empty to keep the default shown below it. Computed defaults are recomputed from the real hardware during the install; a value you enter applies to every node as entered.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 2 }
                    $computedHint = {
                        param ($Property, $Unit)
                        $parts = foreach ($computedDefault in @($state.ComputedDefaults)) {
                            if ($null -ne $computedDefault.$Property) { "$($computedDefault.ComputerName) $($computedDefault.$Property)$Unit" } else { "$($computedDefault.ComputerName) at run time" }
                        }
                        if ($parts) { "Empty: computed - $($parts -join ', ')" } else { 'Empty: computed at run time' }
                    }
                    $memoryHint = & $computedHint 'MaxMemoryMB' ' MB'
                    $singleNode = @($state.Nodes)
                    if ($singleNode.Count -eq 1 -and ($singleNode[0]['MemoryGB'] -is [int] -or $singleNode[0]['MemoryGB'] -is [long]) -and $null -ne @($state.ComputedDefaults)[0].MaxMemoryMB) {
                        $reserveMB = [long]$singleNode[0]['MemoryGB'] * 1024 - @($state.ComputedDefaults)[0].MaxMemoryMB
                        $memoryHint = "Empty: computed $(@($state.ComputedDefaults)[0].MaxMemoryMB) MB (RAM $($singleNode[0]['MemoryGB']) GB - $reserveMB MB for the OS)"
                    }
                    # The default shows greyed in the empty field; only a typed value is saved as an override.
                    $computedPlaceholder = {
                        param ($Property)
                        $values = @($state.ComputedDefaults | ForEach-Object -Process { $_.$Property } | Where-Object -FilterScript { $null -ne $_ } | Select-Object -Unique)
                        if ($values.Count -eq 1) { "$($values[0]) (computed)" } elseif ($values.Count -gt 1) { 'computed per node' } else { 'computed at run time' }
                    }
                    $fields = @(
                        @{ Name = 'maxMemoryMB'; Label = 'Max server memory (MB)'; Hint = $memoryHint; Placeholder = (& $computedPlaceholder 'MaxMemoryMB') }
                        @{ Name = 'maxDop'; Label = 'MAXDOP'; Hint = (& $computedHint 'MaxDop' ''); Placeholder = (& $computedPlaceholder 'MaxDop') }
                        @{ Name = 'costThreshold'; Label = 'Cost threshold'; Hint = 'Cost threshold for parallelism. Empty: SQL Server default'; Placeholder = '5 (SQL Server default)' }
                        @{ Name = 'tempDbFileCount'; Label = 'TempDB data files'; Hint = (& $computedHint 'TempDbFileCount' ''); Placeholder = (& $computedPlaceholder 'TempDbFileCount') }
                        @{ Name = 'tempDbFileSizeMB'; Label = 'TempDB file size (MB)'; Hint = 'Empty: setup default'; Placeholder = '8 (setup default)' }
                        @{ Name = 'errorLogCount'; Label = 'Error log files'; Hint = 'Empty: SQL Server default; 6 to 99'; Placeholder = '6 (SQL Server default)' }
                    )
                    New-UDGrid -Container -Spacing 2 -Children {
                        foreach ($field in $fields) {
                            New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                                New-UDTextbox -Id "wizard-$($field.Name)" -Label $field.Label -HelperText $field.Hint -Placeholder $field.Placeholder -Shrink -Value $(if ($null -ne $state.Answers[$field.Name]) { [string]$state.Answers[$field.Name] }) -FullWidth -Disabled:(-not $isAuthor)
                            }
                        }
                    }
                    $tools = @($state.Answers['optionalTools'])
                    New-UDTypography -Text 'Optional tools' -Variant 'subtitle1' -Sx @{ mt = 2 }
                    New-UDCheckBox -Id 'wizard-tool-MaintenanceSolution' -Label 'Ola Hallengren maintenance solution' -Checked ('MaintenanceSolution' -in $tools) -Disabled:(-not $isAuthor)
                    New-UDCheckBox -Id 'wizard-tool-WhoIsActive' -Label 'sp_WhoIsActive' -Checked ('WhoIsActive' -in $tools) -Disabled:(-not $isAuthor)
                    New-UDCheckBox -Id 'wizard-tool-FirstResponderKit' -Label 'First Responder Kit' -Checked ('FirstResponderKit' -in $tools) -Disabled:(-not $isAuthor)
                }
            }
        }

        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
            $previous = @($wizardSteps | Where-Object -FilterScript { $_.Number -lt $current } | Select-Object -Last 1).Number
            New-UDButton -Text 'Back' -Variant 'outlined' -Disabled:(-not $previous) -OnClick {
                if ($isAuthor) {
                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep $previous -Confirm:$false
                }
                $Session:SqlWizardStep[$DefinitionId] = $previous
                $Session:SqlWizardErrors[$DefinitionId] = @()
                Sync-UDElement -Id 'wizardBody'
            }

            $savedText = if ($state.Source -eq 'Draft' -and $state.UpdatedAt) { 'Draft saved ' + ([datetime]::Parse($state.UpdatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC' } else { '' }
            New-UDTypography -Text $savedText -Variant 'body2' -Sx @{ color = 'text.secondary' }

            New-UDStack -Direction 'row' -Spacing 2 -Children {
                if ($isAuthor) {
                    New-UDButton -Text 'Save draft' -Variant 'outlined' -OnClick {
                        $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep $current -Confirm:$false
                        $Session:SqlWizardErrors[$DefinitionId] = @($result.Errors)
                        Show-UDToast -Message $(if ($result.Valid) { 'Draft saved.' } else { "Draft saved; step $current has $(@($result.Errors).Count) problem(s) to fix." })
                        Sync-UDElement -Id 'wizardBody'
                    }
                }
                $next = @($wizardSteps | Where-Object -FilterScript { $_.Number -gt $current } | Select-Object -First 1).Number
                New-UDButton -Text 'Next' -Variant 'contained' -OnClick {
                    if (-not $isAuthor) {
                        if ($current -lt $lastReadyStep) {
                            $Session:SqlWizardStep[$DefinitionId] = $next
                            Sync-UDElement -Id 'wizardBody'
                        }
                        return
                    }

                    $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount -VolumeLetter $volumeLetters) -NextStep $(if ($current -lt $lastReadyStep) { $next } else { $current }) -Confirm:$false
                    if (-not $result.Valid) {
                        $Session:SqlWizardErrors[$DefinitionId] = @($result.Errors)
                    }
                    elseif ($current -lt $lastReadyStep) {
                        $Session:SqlWizardStep[$DefinitionId] = $next
                        $Session:SqlWizardErrors[$DefinitionId] = @()
                    }
                    else {
                        $Session:SqlWizardErrors[$DefinitionId] = @()
                        Show-UDToast -Message "Step $current is complete and saved. Steps $next and later follow with the next part of the wizard."
                    }
                    Sync-UDElement -Id 'wizardBody'
                }
            }
        }
    }
}
