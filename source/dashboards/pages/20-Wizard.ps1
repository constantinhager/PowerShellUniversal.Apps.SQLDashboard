New-UDPage -Name 'Wizard' -Url '/wizard/:definitionId' -Content {
    # Layout, sections, and texts follow the spec mockups in docs/spec/images (wizard-01 to wizard-08).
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

    New-UDDynamic -Id 'wizardBody' -Content {
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId
        $isAuthor = $state.Permission -eq 'Author'
        $current = $Session:SqlWizardStep[$DefinitionId]
        $nodes = @($state.Nodes)
        $nodeCount = [Math]::Max(1, $nodes.Count)
        $errors = @($Session:SqlWizardErrors[$DefinitionId])
        $answers = $state.Answers
        $instanceName = if ($null -ne $answers['instanceName']) { [string]$answers['instanceName'] } else { 'MSSQLSERVER' }

        # Columns of the volume table of step 5: the drives of the paths and of the volumes entered so far.
        $pathLetters = foreach ($pathField in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
            if ([string]$answers[$pathField] -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
        }
        $nodeLetters = @($nodes | ForEach-Object -Process { $_['Volumes'] } | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_['Letter']).ToUpperInvariant() })
        $volumeLetters = @(@($pathLetters) + $nodeLetters | Where-Object -FilterScript { $_ -match '^[A-Z]$' } | Sort-Object -Unique)

        # Layout helpers; they run while the page renders, so loop variables keep their current values.
        $fieldRow = {
            param ([string]$Label, [scriptblock]$Control, [string]$Note)
            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'flex'; alignItems = 'center'; gap = '16px'; marginBottom = '12px' } } -Content {
                New-UDTypography -Text $Label -Variant 'body2' -Style @{ width = '200px'; flexShrink = '0'; fontWeight = '600' }
                New-UDElement -Tag 'div' -Attributes @{ style = @{ width = '340px'; flexShrink = '0' } } -Content $Control
                if ($Note) {
                    New-UDTypography -Text $Note -Variant 'caption' -Sx @{ color = 'text.secondary' }
                }
            }
        }
        $sectionTitle = {
            param ([string]$Text)
            New-UDTypography -Text $Text -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginTop = '16px'; marginBottom = '8px' }
        }
        $tableStyle = @{ style = @{ width = '100%'; borderCollapse = 'collapse'; fontSize = '14px'; marginBottom = '8px' } }
        $headStyle = @{ style = @{ backgroundColor = '#eef1f5'; textAlign = 'left'; padding = '6px 8px'; fontWeight = '600' } }
        $cellStyle = @{ style = @{ padding = '4px 8px'; borderBottom = '1px solid #e5e7eb'; verticalAlign = 'middle' } }
        $infoBox = {
            param ([string]$Text, [string]$Color = '#eff6ff')
            New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = $Color; borderRadius = '4px'; padding = '10px 14px'; margin = '12px 0'; fontSize = '13px' } } -Content { $Text }
        }

        # Header: definition and step bar
        New-UDCard -Content {
            $versionText = if ($state.Definition.LatestVersion -gt 0) { "v$($state.Definition.LatestVersion)" } else { 'v1' }
            New-UDTypography -Text "Definition: $($state.Definition.Name)  |  $versionText draft  |  Topology: $($state.Topology)  |  Customer $($state.Definition.CustomerName)" -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '12px' }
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
            if (-not $isAuthor) {
                New-UDAlert -Severity 'info' -Text 'You can view this definition. Only an Author of the customer can change it.'
            }
        }

        New-UDGrid -Container -Spacing 2 -Children {
            # Left: the form of the step
            New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 8 -Children {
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
                            New-UDRadioGroup -Id 'wizard-topology' -Value $(if ($state.Topology) { $state.Topology } else { 'Standalone' }) -Disabled:(-not $isAuthor) -Sx @{ flexDirection = 'row'; mb = 2 } -Children {
                                New-UDRadio -Label 'Standalone (one server)' -Value 'Standalone'
                                New-UDRadio -Label 'FCI (phase 3)' -Value 'FCI' -Disabled
                                New-UDRadio -Label 'Availability group (phase 3)' -Value 'AG' -Disabled
                                New-UDRadio -Label 'AG on FCI (phase 3)' -Value 'AGOnFCI' -Disabled
                            }
                            & $fieldRow 'Definition name' { New-UDTypography -Text $state.Definition.Name -Variant 'body2' }
                            & $fieldRow 'Environment' { New-UDTypography -Text $(if ($state.Definition.EnvironmentName) { $state.Definition.EnvironmentName } else { 'none (profiles follow later)' }) -Variant 'body2' }
                            & $fieldRow 'Domain' { New-UDTextbox -Id 'wizard-domain' -Value $answers['domain'] -Placeholder 'contoso.com' -FullWidth -Disabled:(-not $isAuthor) } 'DNS domain of the nodes'

                            & $sectionTitle 'Nodes'
                            $largeMemoryNodes = @($nodes | Where-Object -FilterScript { ($_['MemoryGB'] -is [int] -or $_['MemoryGB'] -is [long]) -and $_['MemoryGB'] -ge 1024 })
                            if ($largeMemoryNodes) {
                                New-UDAlert -Severity 'warning' -Text "Memory is entered in GB: $(@($largeMemoryNodes | ForEach-Object -Process { "$($_['ComputerName']) has $($_['MemoryGB']) GB" }) -join ', '). If you meant MB, enter for example 4096 MB or 4."
                            }
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'Computer name', 'Memory (GB)', 'Logical cores', 'WinRM and operating system', '') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    for ($index = 0; $index -lt $nodeCount; $index++) {
                                        $node = if ($index -lt $nodes.Count) { $nodes[$index] } else { @{} }
                                        $nodeIndex = $index
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-computerName" -Value $node['ComputerName'] -Placeholder 'SQL01' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-memoryGB" -Value $(if ($null -ne $node['MemoryGB']) { [string]$node['MemoryGB'] }) -Placeholder '32 or 4096 MB' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-node-$nodeIndex-logicalCores" -Value $(if ($null -ne $node['LogicalCores']) { [string]$node['LogicalCores'] }) -Placeholder '8' -Disabled:(-not $isAuthor) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDElement -Tag 'span' -Id "wizard-node-$nodeIndex-status" -Content { 'Not tested' } }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                if ($isAuthor) {
                                                    New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                                        $computerName = (Get-UDElement -Id "wizard-node-$nodeIndex-computerName").value
                                                        $domain = (Get-UDElement -Id 'wizard-domain').value
                                                        try {
                                                            $facts = Get-SqlWizardAppNodeFact -ComputerName $computerName -Domain $domain
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-memoryGB" -Properties @{ value = [string]$facts.MemoryGB }
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-logicalCores" -Properties @{ value = [string]$facts.LogicalCores }
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-status" -Content { "Reachable - $($facts.OperatingSystem)" }
                                                            Show-UDToast -Message "Read the facts of $computerName. Save the draft to keep them."
                                                        }
                                                        catch {
                                                            Set-UDElement -Id "wizard-node-$nodeIndex-status" -Content { 'Not reachable' }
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
                            & $sectionTitle 'SQL Server version'
                            New-UDRadioGroup -Id 'wizard-sqlVersion' -Value $state.SqlVersion -Disabled:(-not $isAuthor) -Children {
                                foreach ($version in $versions) {
                                    $status = if ($version.EndOfSupportWarning) { 'extended support ends within 12 months' } else { 'supported' }
                                    New-UDRadio -Label "$($version.Name)  -  extended support until $($version.ExtendedEnd.ToString('yyyy-MM-dd')), $status" -Value $version.Version
                                }
                            }
                            & $infoBox 'SQL Server 2016 and older are hidden: they are out of extended support.' '#f9fafb'
                            if ($state.SqlVersion -and $state.SqlVersion -notin $versions.Version) {
                                & $infoBox "SQL Server $($state.SqlVersion) is no longer offered. Choose another version." '#fff7e6'
                            }
                            & $sectionTitle 'Edition and media'
                            & $fieldRow 'Edition' {
                                New-UDSelect -Id 'wizard-edition' -Variant 'outlined' -DefaultValue $answers['edition'] -FullWidth -Disabled:(-not $isAuthor) -Option {
                                    foreach ($edition in 'Developer', 'Express', 'Evaluation', 'Standard', 'Enterprise') {
                                        New-UDSelectOption -Name $edition -Value $edition
                                    }
                                }
                            }
                            & $fieldRow 'Setup media' { New-UDTextbox -Id 'wizard-mediaPath' -Value $answers['mediaPath'] -Placeholder '\\fileserver\media\SQL2022' -FullWidth -Disabled:(-not $isAuthor) } 'UNC path of the extracted setup media'
                            & $fieldRow 'Cumulative update' { New-UDTextbox -Id 'wizard-updatePath' -Value $answers['updatePath'] -Placeholder '\\fileserver\media\SQL2022-CU' -FullWidth -Disabled:(-not $isAuthor) } 'Optional; UNC path of the update folder'
                            & $fieldRow 'Product key' { New-UDTextbox -Id 'wizard-productKeySecret' -Value $answers['productKeySecret'] -Placeholder 'sql2022-ent-pid' -FullWidth -Disabled:(-not $isAuthor) } 'Optional; name of the secret on the run host'
                        }
                        3 {
                            New-UDTypography -Text '3  Features and instance' -Variant 'h6' -GutterBottom
                            $features = @($answers['features'])
                            & $sectionTitle 'Features'
                            New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = '1fr 1fr'; columnGap = '24px' } } -Content {
                                New-UDElement -Tag 'div' -Content { New-UDCheckBox -Id 'wizard-feature-Engine' -Label 'Database Engine (required)' -Checked $true -Disabled }
                                New-UDElement -Tag 'div' -Content { New-UDCheckBox -Id 'wizard-feature-Replication' -Label 'Replication' -Checked ('Replication' -in $features) -Disabled:(-not $isAuthor) }
                                New-UDElement -Tag 'div' -Content { New-UDCheckBox -Id 'wizard-feature-FullText' -Label 'Full-Text Search' -Checked ('FullText' -in $features) -Disabled:(-not $isAuthor) }
                            }

                            & $sectionTitle 'Instance'
                            $isDefault = $instanceName -eq 'MSSQLSERVER'
                            New-UDRadioGroup -Id 'wizard-instanceType' -Value $(if ($isDefault) { 'Default' } else { 'Named' }) -Disabled:(-not $isAuthor) -Children {
                                New-UDRadio -Label 'Default instance (MSSQLSERVER)' -Value 'Default'
                                New-UDRadio -Label 'Named instance' -Value 'Named'
                            } -OnChange {
                                $stepInput = Get-SqlWizardAppStepInput -Step 3
                                $stepInput['instanceType'] = $EventData
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 3 -Value $stepInput -CurrentStep 3 -Confirm:$false
                                Sync-UDElement -Id 'wizardBody'
                            }
                            if (-not $isDefault) {
                                & $fieldRow 'Instance name' { New-UDTextbox -Id 'wizard-instanceName' -Value $instanceName -Placeholder 'SALES' -FullWidth -Disabled:(-not $isAuthor) } 'Up to 16 letters, digits, or underscores'
                            }

                            & $sectionTitle 'Collation'
                            & $fieldRow 'Collation' { New-UDAutocomplete -Id 'wizard-collation' -Options @(Get-SqlWizardAppCollation) -Value $answers['collation'] -FullWidth -Disabled:(-not $isAuthor) } 'Type to search, for example Latin1_General_CI_AS'
                            & $infoBox "The same features and collation are applied to all $($nodes.Count) node(s)."
                        }
                        4 {
                            New-UDTypography -Text '4  Service accounts and security' -Variant 'h6' -GutterBottom
                            $engineAccount = $answers['engineAccount']
                            $agentAccount = $answers['agentAccount']
                            $accountType = if ($engineAccount -is [System.Collections.IDictionary] -and $engineAccount['type']) { $engineAccount['type'] } else { 'Gmsa' }
                            & $sectionTitle 'Account type'
                            New-UDRadioGroup -Id 'wizard-accountType' -Value $accountType -Disabled:(-not $isAuthor) -Sx @{ flexDirection = 'row' } -Children {
                                New-UDRadio -Label 'gMSA (default)' -Value 'Gmsa'
                                New-UDRadio -Label 'Domain user: password from a secret' -Value 'DomainUser'
                                New-UDRadio -Label 'Virtual accounts (standalone only)' -Value 'Virtual'
                            } -OnChange {
                                $stepInput = Get-SqlWizardAppStepInput -Step 4
                                $stepInput['accountType'] = $EventData
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 4 -Value $stepInput -CurrentStep 4 -Confirm:$false
                                Sync-UDElement -Id 'wizardBody'
                            }

                            $hasAgent = $answers['edition'] -ne 'Express'
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        $headers = if ($accountType -eq 'DomainUser') { 'Service', 'Account', 'Password secret' } else { 'Service', 'Account', 'Note' }
                                        foreach ($header in $headers) {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    if ($accountType -eq 'Virtual') {
                                        $virtualNames = if ($instanceName -eq 'MSSQLSERVER') { @('MSSQLSERVER', 'SQLSERVERAGENT', 'MSSQLFDLauncher') } else { @("MSSQL`$$instanceName", "SQLAgent`$$instanceName", "MSSQLFDLauncher`$$instanceName") }
                                        $services = @(@{ Name = 'Database Engine'; Account = "NT Service\$($virtualNames[0])" })
                                        if ($hasAgent) {
                                            $services += @{ Name = 'SQL Server Agent'; Account = "NT Service\$($virtualNames[1])" }
                                        }
                                        if ('FullText' -in @($answers['features'])) {
                                            $services += @{ Name = 'Full-Text'; Account = "NT Service\$($virtualNames[2])" }
                                        }
                                        foreach ($service in $services) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $service.Name }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $service.Account }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { 'Virtual account' }
                                            }
                                        }
                                    }
                                    else {
                                        $rows = @(@{ Name = 'Database Engine'; Prefix = 'engine'; Account = $engineAccount; Placeholder = $(if ($accountType -eq 'Gmsa') { 'CONTOSO\sqlsvc01$' } else { 'CONTOSO\svc-sql' }) })
                                        if ($hasAgent) {
                                            $separateAgent = $agentAccount -is [System.Collections.IDictionary] -and $engineAccount -is [System.Collections.IDictionary] -and $agentAccount['name'] -ne $engineAccount['name']
                                            $rows += @{ Name = 'SQL Server Agent'; Prefix = 'agent'; Account = $(if ($separateAgent) { $agentAccount }); Placeholder = 'empty: same as the engine' }
                                        }
                                        foreach ($row in $rows) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $row.Name }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-$($row.Prefix)AccountName" -Value $(if ($row.Account -is [System.Collections.IDictionary]) { $row.Account['name'] }) -Placeholder $row.Placeholder -FullWidth -Disabled:(-not $isAuthor) }
                                                if ($accountType -eq 'DomainUser') {
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content { New-UDTextbox -Id "wizard-$($row.Prefix)AccountSecret" -Value $(if ($row.Account -is [System.Collections.IDictionary]) { $row.Account['secretName'] }) -Placeholder $(if ($row.Prefix -eq 'agent') { 'empty: same as the engine' } else { 'svc-sql-password' }) -FullWidth -Disabled:(-not $isAuthor) }
                                                }
                                                else {
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content { 'gMSA; must exist already' }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            $accountNote = switch ($accountType) {
                                'Virtual' { 'Virtual accounts are the Microsoft default for a standalone server. No AD objects are needed: no gMSA request, and SPNs register under the computer account. LocalSystem and Network Service are not offered.' }
                                'Gmsa' { 'gMSA: least privilege, no password to manage, network access as the computer account. The node must be allowed to retrieve the gMSA password; PreInstall tests it.' }
                                default { 'Domain user: the passwords come from the named secrets on the run host and are never stored in the package.' }
                            }
                            & $infoBox $accountNote '#f5f3ff'

                            & $sectionTitle 'Authentication'
                            New-UDRadioGroup -Id 'wizard-authenticationMode' -Value $(if ($answers['authenticationMode']) { $answers['authenticationMode'] } else { 'Windows' }) -Disabled:(-not $isAuthor) -Sx @{ flexDirection = 'row' } -Children {
                                New-UDRadio -Label 'Windows authentication' -Value 'Windows'
                                New-UDRadio -Label 'Mixed mode' -Value 'Mixed'
                            } -OnChange {
                                $stepInput = Get-SqlWizardAppStepInput -Step 4
                                $stepInput['authenticationMode'] = $EventData
                                $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 4 -Value $stepInput -CurrentStep 4 -Confirm:$false
                                Sync-UDElement -Id 'wizardBody'
                            }
                            if ($answers['authenticationMode'] -eq 'Mixed') {
                                & $fieldRow 'sa password' { New-UDTextbox -Id 'wizard-saSecretName' -Value $answers['saSecretName'] -Placeholder 'sql-sa' -FullWidth -Disabled:(-not $isAuthor) } 'Name of the secret on the run host'
                            }
                            & $fieldRow 'sysadmin groups' { New-UDTextbox -Id 'wizard-sysadminGroups' -Value (@($answers['sysadminGroups'] | Where-Object -FilterScript { $_ }) -join ', ') -Placeholder 'CONTOSO\SQL-Admins' -FullWidth -Disabled:(-not $isAuthor) } 'DOMAIN\group, separated by commas'
                        }
                        5 {
                            New-UDTypography -Text '5  Storage layout' -Variant 'h6' -GutterBottom
                            $nodesWithVolumes = @($nodes | Where-Object -FilterScript { @($_['Volumes'] | Where-Object -FilterScript { $null -ne $_ }).Count -gt 0 })
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'Purpose', 'Path', 'Volume', 'Check') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    foreach ($pathField in @(
                                            @{ Name = 'dataPath'; Label = 'Data'; Example = 'D:\MSSQL\Data' }
                                            @{ Name = 'logPath'; Label = 'Log'; Example = 'L:\MSSQL\Log' }
                                            @{ Name = 'tempDbPath'; Label = 'TempDB'; Example = 'T:\MSSQL\TempDB' }
                                            @{ Name = 'backupPath'; Label = 'Backup'; Example = 'B:\MSSQL\Backup' }
                                        )) {
                                        $pathId = "wizard-$($pathField.Name)"
                                        $letter = if ([string]$answers[$pathField.Name] -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
                                        $missingOn = @($nodesWithVolumes | Where-Object -FilterScript { $letter -and $letter -notin @($_['Volumes'] | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_['Letter']).ToUpperInvariant() }) } | ForEach-Object -Process { $_['ComputerName'] })
                                        $checkText = if (-not $letter) { '-' } elseif ($missingOn) { "Missing on $($missingOn -join ', ')" } elseif ($nodesWithVolumes.Count -gt 0) { 'OK' } else { 'Not checked' }
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $pathField.Label }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                # A path on a new drive adds a column to the volume check.
                                                New-UDTextbox -Id $pathId -Value $answers[$pathField.Name] -Placeholder $pathField.Example -FullWidth -Disabled:(-not $isAuthor) -OnBlur {
                                                    if (-not $isAuthor) {
                                                        return
                                                    }
                                                    $typed = [string](Get-UDElement -Id $pathId).value
                                                    if ($typed -match '^([A-Za-z]):' -and $Matches[1].ToUpperInvariant() -notin $volumeLetters) {
                                                        $null = Save-SqlWizardAppDraft -DefinitionId $DefinitionId -Step 5 -Value (Get-SqlWizardAppStepInput -Step 5 -NodeCount $nodeCount -VolumeLetter $volumeLetters) -CurrentStep 5 -Confirm:$false
                                                        Sync-UDElement -Id 'wizardBody'
                                                    }
                                                }
                                            }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $(if ($letter) { "$($letter):" } else { '-' }) }
                                            New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $checkText }
                                        }
                                    }
                                }
                            }
                            New-UDElement -Tag 'div' -Content {
                                New-UDCheckBox -Id 'wizard-checkAllocationUnit' -Label 'Check the 64 KB allocation unit of the data, log, and TempDB volumes (PreInstall step; warns, never formats)' -Checked $(if ($null -ne $answers['checkAllocationUnit']) { [bool]$answers['checkAllocationUnit'] } else { $true }) -Disabled:(-not $isAuthor)
                            }
                            & $infoBox 'Each path must be on a drive every node has. Enter the volume sizes in the volume check per node on the right, or look them up; a node without sizes is not checked.'
                        }
                        6 {
                            New-UDTypography -Text '6  Network' -Variant 'h6' -GutterBottom
                            & $fieldRow 'TCP port' { New-UDTextbox -Id 'wizard-tcpPort' -Value $(if ($null -ne $answers['tcpPort']) { [string]$answers['tcpPort'] } else { '1433' }) -FullWidth -Disabled:(-not $isAuthor) } 'Static; 1024 to 65535, not 1434, 5985, or 5986'
                            New-UDElement -Tag 'div' -Content {
                                New-UDCheckBox -Id 'wizard-openFirewall' -Label 'Create a Windows firewall rule for the port' -Checked $(if ($null -ne $answers['openFirewall']) { [bool]$answers['openFirewall'] } else { $true }) -Disabled:(-not $isAuthor)
                            }
                            New-UDElement -Tag 'div' -Content {
                                New-UDCheckBox -Id 'wizard-registerSpn' -Label 'Register the SPNs where the deploy identity has the rights' -Checked $(if ($null -ne $answers['registerSpn']) { [bool]$answers['registerSpn'] } else { $true }) -Disabled:(-not $isAuthor)
                            }
                            & $sectionTitle 'TLS certificate'
                            & $fieldRow 'Thumbprint' { New-UDTextbox -Id 'wizard-tlsThumbprint' -Value $answers['tlsThumbprint'] -Placeholder 'optional' -FullWidth -Disabled:(-not $isAuthor) } 'Certificate in the machine store of every node; empty: none'

                            & $sectionTitle 'Service principal names'
                            $port = if ($null -ne $answers['tcpPort']) { $answers['tcpPort'] } else { 1433 }
                            $engineAccount = $answers['engineAccount']
                            $spnAccount = if ($engineAccount -is [System.Collections.IDictionary] -and $engineAccount['type'] -ne 'Virtual' -and $engineAccount['name']) { $engineAccount['name'] } else { 'computer account' }
                            $spnMode = if ($answers['registerSpn'] -eq $false) { 'Verify only' } else { 'Register, else report' }
                            New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                New-UDElement -Tag 'thead' -Content {
                                    New-UDElement -Tag 'tr' -Content {
                                        foreach ($header in 'SPN', 'Account', 'Mode') {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { $header }
                                        }
                                    }
                                }
                                New-UDElement -Tag 'tbody' -Content {
                                    foreach ($node in $nodes) {
                                        $hostName = if ($answers['domain']) { "$($node['ComputerName']).$($answers['domain'])" } else { $node['ComputerName'] }
                                        $instanceSpn = if ($instanceName -eq 'MSSQLSERVER') { "MSSQLSvc/$hostName" } else { "MSSQLSvc/$($hostName):$instanceName" }
                                        foreach ($spn in @("MSSQLSvc/$($hostName):$port", $instanceSpn)) {
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spn }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spnAccount }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $spnMode }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        8 {
                            New-UDTypography -Text '8  Instance configuration' -Variant 'h6' -GutterBottom
                            New-UDTypography -Text 'Leave a field empty to keep the default shown in it. Computed defaults are recomputed from the real hardware during the install; a value you enter applies to every node as entered.' -Variant 'body2' -Sx @{ color = 'text.secondary'; mb = 2 }
                            $computedDefaults = @($state.ComputedDefaults)
                            $computedValue = {
                                param ($Property)
                                $values = @($computedDefaults | ForEach-Object -Process { $_.$Property } | Where-Object -FilterScript { $null -ne $_ } | Select-Object -Unique)
                                if ($values.Count -eq 1) { "$($values[0]) (computed)" } elseif ($values.Count -gt 1) { 'computed per node' } else { 'computed at run time' }
                            }
                            $memoryNote = 'computed per node'
                            if ($nodes.Count -eq 1 -and ($nodes[0]['MemoryGB'] -is [int] -or $nodes[0]['MemoryGB'] -is [long]) -and $null -ne $computedDefaults[0].MaxMemoryMB) {
                                $memoryNote = "computed: RAM $($nodes[0]['MemoryGB']) GB - $([long]$nodes[0]['MemoryGB'] * 1024 - $computedDefaults[0].MaxMemoryMB) MB for the OS"
                            }
                            foreach ($field in @(
                                    @{ Name = 'maxMemoryMB'; Label = 'Max server memory (MB)'; Placeholder = (& $computedValue 'MaxMemoryMB'); Note = $memoryNote }
                                    @{ Name = 'maxDop'; Label = 'MAXDOP'; Placeholder = (& $computedValue 'MaxDop'); Note = 'computed: logical cores, at most 8' }
                                    @{ Name = 'costThreshold'; Label = 'Cost threshold for parallelism'; Placeholder = '5 (SQL Server default)'; Note = '0 to 32767' }
                                    @{ Name = 'tempDbFileCount'; Label = 'TempDB data files'; Placeholder = (& $computedValue 'TempDbFileCount'); Note = 'computed: logical cores, at most 8' }
                                    @{ Name = 'tempDbFileSizeMB'; Label = 'TempDB file size (MB)'; Placeholder = '8 (setup default)'; Note = '8 to 1048576' }
                                    @{ Name = 'errorLogCount'; Label = 'Error log files'; Placeholder = '6 (SQL Server default)'; Note = '6 to 99' }
                                )) {
                                & $fieldRow $field.Label { New-UDTextbox -Id "wizard-$($field.Name)" -Value $(if ($null -ne $answers[$field.Name]) { [string]$answers[$field.Name] }) -Placeholder $field.Placeholder -FullWidth -Disabled:(-not $isAuthor) } $field.Note
                            }
                            $tools = @($answers['optionalTools'])
                            & $sectionTitle 'Optional tooling'
                            foreach ($tool in @(
                                    @{ Name = 'MaintenanceSolution'; Label = 'Ola Hallengren maintenance solution' }
                                    @{ Name = 'WhoIsActive'; Label = 'sp_WhoIsActive' }
                                    @{ Name = 'FirstResponderKit'; Label = 'First Responder Kit' }
                                )) {
                                New-UDElement -Tag 'div' -Content {
                                    New-UDCheckBox -Id "wizard-tool-$($tool.Name)" -Label $tool.Label -Checked ($tool.Name -in $tools) -Disabled:(-not $isAuthor)
                                }
                            }
                        }
                    }
                }
            }

            # Right: preview of the generated configuration, or the information the step needs
            New-UDGrid -Item -ExtraSmallSize 12 -MediumSize 4 -Children {
                switch ($current) {
                    1 {
                        New-UDCard -Content {
                            New-UDTypography -Text 'Profile layers applied' -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '8px' }
                            foreach ($layer in @(
                                    @{ Name = 'Global baseline'; Note = 'company standards' }
                                    @{ Name = $(if ($state.Definition.EnvironmentName) { $state.Definition.EnvironmentName } else { 'No environment' }); Note = 'environment profile' }
                                    @{ Name = 'No site'; Note = 'site and domain profile' }
                                    @{ Name = $state.Definition.Name; Note = 'this definition' }
                                )) {
                                New-UDElement -Tag 'div' -Attributes @{ style = @{ backgroundColor = '#f9fafb'; border = '1px solid #e5e7eb'; borderRadius = '4px'; padding = '8px 12px'; marginBottom = '8px' } } -Content {
                                    New-UDTypography -Text $layer.Name -Variant 'body2' -Style @{ fontWeight = '600' }
                                    New-UDTypography -Text $layer.Note -Variant 'caption' -Sx @{ color = 'text.secondary' }
                                }
                            }
                            & $infoBox 'Reachability is a hint only; nothing is changed on the nodes. Look up needs read access over WinRM for the PSU service account; otherwise enter the facts by hand.'
                        }
                    }
                    5 {
                        New-UDCard -Content {
                            New-UDTypography -Text 'Volume check per node' -Variant 'subtitle1' -Style @{ fontWeight = '600'; marginBottom = '8px' }
                            if ($volumeLetters.Count -eq 0) {
                                & $infoBox 'Enter the paths first: the table gets one column per drive they use.'
                            }
                            elseif ($nodes.Count -eq 0) {
                                & $infoBox 'Add the nodes on step 1 first.'
                            }
                            else {
                                New-UDElement -Tag 'table' -Attributes $tableStyle -Content {
                                    New-UDElement -Tag 'thead' -Content {
                                        New-UDElement -Tag 'tr' -Content {
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { 'Node' }
                                            foreach ($letter in $volumeLetters) {
                                                New-UDElement -Tag 'th' -Attributes $headStyle -Content { "$($letter): GB" }
                                            }
                                            New-UDElement -Tag 'th' -Attributes $headStyle -Content { '' }
                                        }
                                    }
                                    New-UDElement -Tag 'tbody' -Content {
                                        for ($index = 0; $index -lt $nodes.Count; $index++) {
                                            $node = $nodes[$index]
                                            $nodeIndex = $index
                                            New-UDElement -Tag 'tr' -Content {
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content { $node['ComputerName'] }
                                                foreach ($letter in $volumeLetters) {
                                                    $volume = @($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ -and ([string]$_['Letter']).ToUpperInvariant() -eq $letter }) | Select-Object -First 1
                                                    New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                        New-UDTextbox -Id "wizard-volume-$nodeIndex-$letter" -Value $(if ($volume -and $null -ne $volume['SizeGB']) { [string]$volume['SizeGB'] }) -Placeholder '-' -Disabled:(-not $isAuthor)
                                                    }
                                                }
                                                New-UDElement -Tag 'td' -Attributes $cellStyle -Content {
                                                    if ($isAuthor) {
                                                        New-UDButton -Text 'Look up' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                                            try {
                                                                $facts = Get-SqlWizardAppNodeFact -ComputerName $node['ComputerName'] -Domain $answers['domain']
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
                                                                if ($allocation) {
                                                                    $message += " Allocation unit: $allocation."
                                                                }
                                                                Show-UDToast -Message "$message Save the draft to keep the sizes."
                                                            }
                                                            catch {
                                                                Show-UDToast -Message $_.Exception.Message -Duration 10000
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                New-UDTypography -Text 'Sizes in GB, typed or read with Look up; nothing is changed on the nodes.' -Variant 'caption' -Sx @{ color = 'text.secondary' }
                            }
                        }
                    }
                    default {
                        $nodeFile = if ($nodes.Count -eq 1 -and $nodes[0]['ComputerName']) { "config/$($nodes[0]['ComputerName']).psd1" } else { 'config/node.psd1' }
                        $previewFile = if ($current -in 2, 3, 6) { 'config/topology.psd1' } else { $nodeFile }
                        $previewText = Get-SqlWizardAppStepPreview -DefinitionId $DefinitionId -Step $current
                        New-UDCard -Style @{ backgroundColor = '#0f172a'; color = '#e2e8f0'; minHeight = '420px' } -Content {
                            New-UDTypography -Text "Preview: $previewFile" -Variant 'subtitle2' -Style @{ color = '#93c5fd'; marginBottom = '8px' }
                            New-UDElement -Tag 'pre' -Attributes @{ style = @{ margin = '0'; whiteSpace = 'pre-wrap'; fontFamily = 'Consolas, monospace'; fontSize = '12px'; color = '#e2e8f0' } } -Content { $previewText }
                        }
                    }
                }
            }
        }

        # Footer: navigation
        New-UDCard -Content {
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
}
