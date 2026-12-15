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
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount) -CurrentStep $target -Confirm:$false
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
                    New-UDTypography -Text 'Memory, cores, and volumes are optional; the install recomputes its defaults from the real hardware. Look up reads them over WinRM when the PSU host can reach the node; nothing is changed on it.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                    for ($index = 0; $index -lt $nodeCount; $index++) {
                        $node = if ($index -lt @($state.Nodes).Count) { @($state.Nodes)[$index] } else { @{} }
                        $volumesText = (@($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { if ($null -ne $_['SizeGB']) { "$($_['Letter'])=$($_['SizeGB'])" } else { "$($_['Letter'])" } }) -join ', ')
                        $nodeIndex = $index
                        New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                            New-UDTextbox -Id "wizard-node-$index-computerName" -Label 'Computer name' -Value $node['ComputerName'] -Disabled:(-not $isAuthor)
                            New-UDTextbox -Id "wizard-node-$index-memoryGB" -Label 'Memory (GB)' -Value $(if ($null -ne $node['MemoryGB']) { [string]$node['MemoryGB'] }) -Disabled:(-not $isAuthor)
                            New-UDTextbox -Id "wizard-node-$index-logicalCores" -Label 'Logical cores' -Value $(if ($null -ne $node['LogicalCores']) { [string]$node['LogicalCores'] }) -Disabled:(-not $isAuthor)
                            New-UDTextbox -Id "wizard-node-$index-volumes" -Label 'Volumes' -HelperText 'S=40, T=100 (GB)' -Value $volumesText -Disabled:(-not $isAuthor)
                            if ($isAuthor) {
                                New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                    $computerName = (Get-UDElement -Id "wizard-node-$nodeIndex-computerName").value
                                    $domain = (Get-UDElement -Id 'wizard-domain').value
                                    try {
                                        $facts = Get-SqlWizardAppNodeFact -ComputerName $computerName -Domain $domain
                                        Set-UDElement -Id "wizard-node-$nodeIndex-memoryGB" -Properties @{ value = [string]$facts.MemoryGB }
                                        Set-UDElement -Id "wizard-node-$nodeIndex-logicalCores" -Properties @{ value = [string]$facts.LogicalCores }
                                        Set-UDElement -Id "wizard-node-$nodeIndex-volumes" -Properties @{ value = (@($facts.Volumes | ForEach-Object -Process { "$($_.Letter)=$($_.SizeGB)" }) -join ', ') }
                                        Show-UDToast -Message "Read the facts of $computerName. Save the draft to keep them."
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
                    $volumeSummary = @(foreach ($node in @($state.Nodes)) {
                            $letters = @($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { if ($null -ne $_['SizeGB']) { "$($_['Letter']): $($_['SizeGB']) GB" } else { "$($_['Letter']):" } })
                            "$($node['ComputerName']): $(if ($letters) { $letters -join ', ' } else { 'no volumes entered' })"
                        })
                    New-UDAlert -Severity 'info' -Text "Volumes from step 1 - $($volumeSummary -join '; '). Each path must be on a drive every node has; nodes without volumes are not checked."
                    foreach ($pathField in @(
                            @{ Name = 'dataPath'; Label = 'Data files'; Example = 'D:\MSSQL\Data' }
                            @{ Name = 'logPath'; Label = 'Log files'; Example = 'L:\MSSQL\Log' }
                            @{ Name = 'tempDbPath'; Label = 'TempDB'; Example = 'T:\MSSQL\TempDB' }
                            @{ Name = 'backupPath'; Label = 'Backups'; Example = 'B:\MSSQL\Backup' }
                        )) {
                        New-UDTextbox -Id "wizard-$($pathField.Name)" -Label $pathField.Label -HelperText "Local path on the node, for example $($pathField.Example)" -Value $state.Answers[$pathField.Name] -FullWidth -Disabled:(-not $isAuthor)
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
                    $computedText = @(foreach ($computedDefault in @($state.ComputedDefaults)) {
                            $memoryText = if ($null -ne $computedDefault.MaxMemoryMB) { "$($computedDefault.MaxMemoryMB) MB" } else { 'at run time' }
                            $dopText = if ($null -ne $computedDefault.MaxDop) { $computedDefault.MaxDop } else { 'at run time' }
                            "$($computedDefault.ComputerName): max memory $memoryText, MAXDOP $dopText, TempDB files $(if ($null -ne $computedDefault.TempDbFileCount) { $computedDefault.TempDbFileCount } else { 'at run time' })"
                        })
                    New-UDAlert -Severity 'info' -Text "Leave a field empty to use the computed default, recomputed from the real hardware during the install. From the node facts of step 1: $(if ($computedText) { $computedText -join '; ' } else { 'no nodes yet' })."
                    New-UDStack -Direction 'row' -Spacing 2 -Children {
                        New-UDTextbox -Id 'wizard-maxMemoryMB' -Label 'Max server memory (MB)' -HelperText 'At least 512, at most the smallest node' -Value $(if ($null -ne $state.Answers['maxMemoryMB']) { [string]$state.Answers['maxMemoryMB'] }) -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-maxDop' -Label 'MAXDOP' -HelperText '0 to 64' -Value $(if ($null -ne $state.Answers['maxDop']) { [string]$state.Answers['maxDop'] }) -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-costThreshold' -Label 'Cost threshold for parallelism' -HelperText '0 to 32767' -Value $(if ($null -ne $state.Answers['costThreshold']) { [string]$state.Answers['costThreshold'] }) -Disabled:(-not $isAuthor)
                    }
                    New-UDStack -Direction 'row' -Spacing 2 -Children {
                        New-UDTextbox -Id 'wizard-tempDbFileCount' -Label 'TempDB data files' -HelperText '1 to 64' -Value $(if ($null -ne $state.Answers['tempDbFileCount']) { [string]$state.Answers['tempDbFileCount'] }) -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-tempDbFileSizeMB' -Label 'TempDB file size (MB)' -HelperText '8 to 1048576' -Value $(if ($null -ne $state.Answers['tempDbFileSizeMB']) { [string]$state.Answers['tempDbFileSizeMB'] }) -Disabled:(-not $isAuthor)
                        New-UDTextbox -Id 'wizard-errorLogCount' -Label 'Error log files' -HelperText '6 to 99' -Value $(if ($null -ne $state.Answers['errorLogCount']) { [string]$state.Answers['errorLogCount'] }) -Disabled:(-not $isAuthor)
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
                    $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount) -CurrentStep $previous -Confirm:$false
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
                        $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount) -CurrentStep $current -Confirm:$false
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

                    $result = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step $current -Value (Get-SqlWizardAppStepInput -Step $current -NodeCount $nodeCount) -NextStep $(if ($current -lt $lastReadyStep) { $next } else { $current }) -Confirm:$false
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
