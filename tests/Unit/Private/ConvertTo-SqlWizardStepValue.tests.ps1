BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardStepValue' -Tag 'Unit' {
    It 'Trims text, reads numbers, and turns empty fields into $null' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $value = @{
                topology = 'Standalone'
                domain   = ' contoso.com '
                nodes    = @(
                    @{ ComputerName = ' SQL01 '; MemoryGB = '32'; LogicalCores = '' }
                )
            }

            $result = ConvertTo-SqlWizardStepValue -Step 1 -Value $value

            $result.domain | Should -Be 'contoso.com'
            $result.nodes[0].ComputerName | Should -Be 'SQL01'
            $result.nodes[0].MemoryGB | Should -Be 32
            $result.nodes[0].MemoryGB | Should -BeOfType [int]
            $result.nodes[0].LogicalCores | Should -BeNullOrEmpty
            $result.nodes[0].ContainsKey('Volumes') | Should -BeFalse
        }
    }

    It 'Reads node memory <Text> as <Expected> GB' -ForEach @(
        @{ Text = '4096 MB'; Expected = 4 }
        @{ Text = '4096MB'; Expected = 4 }
        @{ Text = '16 GB'; Expected = 16 }
        @{ Text = '64'; Expected = 64 }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Text = $Text; Expected = $Expected } -ScriptBlock {
            param ($Text, $Expected)
            (ConvertTo-SqlWizardStepValue -Step 1 -Value @{ nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = $Text }) }).nodes[0].MemoryGB | Should -Be $Expected
        }
    }

    It 'Turns the volume table of step 5 into one volume list per node, leaving empty sizes out' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $value = @{ dataPath = 'D:\Data'; checkAllocationUnit = 'true'; nodeVolumes = @(@{ D = '100'; L = ' ' }, @{ D = ''; L = '' }) }

            $result = ConvertTo-SqlWizardStepValue -Step 5 -Value $value

            $result.nodeVolumes.Count | Should -Be 2
            $result.nodeVolumes[0].Count | Should -Be 1
            $result.nodeVolumes[0][0].Letter | Should -Be 'D'
            $result.nodeVolumes[0][0].SizeGB | Should -Be 100
            $result.nodeVolumes[1].Count | Should -Be 0
            $result.checkAllocationUnit | Should -BeTrue
        }
    }

    It 'Keeps a number it cannot read as text, so validation reports it' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $result = ConvertTo-SqlWizardStepValue -Step 1 -Value @{ nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '32 gigabytes' }) }

            $result.nodes[0].MemoryGB | Should -Be '32 gigabytes'
            Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '' -Answers @{ domain = 'contoso.com' } -Node $result.nodes -SupportedSqlVersion @() -Step 1 |
                Select-Object -ExpandProperty Message | Should -Be 'Enter a whole number.'
        }
    }

    It 'Returns <Expected> as the instance name for <Type>' -ForEach @(
        @{ Type = 'Default'; Name = 'IGNORED'; Expected = 'MSSQLSERVER' }
        @{ Type = 'Named'; Name = ' SALES '; Expected = 'SALES' }
        @{ Type = 'Named'; Name = $null; Expected = '' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Type = $Type; Name = $Name; Expected = $Expected } -ScriptBlock {
            param ($Type, $Name, $Expected)
            (ConvertTo-SqlWizardStepValue -Step 3 -Value @{ instanceType = $Type; instanceName = $Name; features = 'Engine, FullText' }).instanceName | Should -Be $Expected
        }
    }

    It 'Reads features from a list or comma-separated text' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            (ConvertTo-SqlWizardStepValue -Step 3 -Value @{ features = 'Engine, FullText' }).features | Should -Be @('Engine', 'FullText')
            (ConvertTo-SqlWizardStepValue -Step 3 -Value @{ features = @('Engine', '') }).features | Should -Be @('Engine')
        }
    }

    It 'Builds both service accounts from one account type, the agent defaulting to the engine' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $value = @{ accountType = 'DomainUser'; engineAccountName = 'CONTOSO\svc-sql'; engineAccountSecret = 'svc-sql-pw'; agentAccountName = ' '; authenticationMode = 'Windows'; saSecretName = 'ignored'; sysadminGroups = "CONTOSO\SQL-Admins, CONTOSO\DBA`nCONTOSO\Ops" }

            $result = ConvertTo-SqlWizardStepValue -Step 4 -Value $value

            $result.engineAccount | Should -BeOfType [hashtable]
            $result.agentAccount.name | Should -Be 'CONTOSO\svc-sql'
            $result.agentAccount.secretName | Should -Be 'svc-sql-pw'
            $result.saSecretName | Should -BeNullOrEmpty
            $result.sysadminGroups | Should -Be @('CONTOSO\SQL-Admins', 'CONTOSO\DBA', 'CONTOSO\Ops')
            Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '2022' -Answers $result -Node @() -SupportedSqlVersion @('2022') -Step 4 | Should -BeNullOrEmpty
        }
    }

    It 'Keeps the gMSA OU only for a gMSA, and checks it as a distinguished name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $gmsa = ConvertTo-SqlWizardStepValue -Step 4 -Value @{ accountType = 'Gmsa'; engineAccountName = 'CONTOSO\sqlerp01$'; gmsaOu = ' OU=SQL,OU=Servers,DC=contoso,DC=com '; authenticationMode = 'Windows'; sysadminGroups = 'CONTOSO\DBA' }
            $user = ConvertTo-SqlWizardStepValue -Step 4 -Value @{ accountType = 'DomainUser'; engineAccountName = 'CONTOSO\svc'; engineAccountSecret = 's'; gmsaOu = 'OU=SQL,DC=contoso,DC=com' }
            $wrong = ConvertTo-SqlWizardStepValue -Step 4 -Value @{ accountType = 'Gmsa'; engineAccountName = 'CONTOSO\sqlerp01$'; gmsaOu = 'SQL Servers'; authenticationMode = 'Windows'; sysadminGroups = 'CONTOSO\DBA' }

            $gmsa.gmsaOu | Should -BeExactly 'OU=SQL,OU=Servers,DC=contoso,DC=com'
            $user.gmsaOu | Should -BeNullOrEmpty
            Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '2022' -Answers $gmsa -Node @() -SupportedSqlVersion @('2022') -Step 4 | Should -BeNullOrEmpty
            $errors = @(Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '2022' -Answers $wrong -Node @() -SupportedSqlVersion @('2022') -Step 4)
            $errors.Field | Should -Be @('gmsaOu')
        }
    }

    It 'Gives virtual accounts no name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $result = ConvertTo-SqlWizardStepValue -Step 4 -Value @{ accountType = 'Virtual'; engineAccountName = 'CONTOSO\x$' }

            $result.engineAccount.Keys | Should -Be @('type')
            $result.agentAccount.type | Should -Be 'Virtual'
        }
    }

    It 'Reads port, flags, and numeric overrides, and drops empty optional values' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $network = ConvertTo-SqlWizardStepValue -Step 6 -Value @{ tcpPort = ' 1433 '; openFirewall = $true; registerSpn = 'false'; tlsThumbprint = '' }
            $network.tcpPort | Should -Be 1433
            $network.registerSpn | Should -BeFalse
            $network.tlsThumbprint | Should -BeNullOrEmpty

            $configuration = ConvertTo-SqlWizardStepValue -Step 8 -Value @{ maxMemoryMB = '4096'; maxDop = ''; optionalTools = @() }
            $configuration.maxMemoryMB | Should -Be 4096
            $configuration.maxDop | Should -BeNullOrEmpty
            $configuration.optionalTools | Should -BeNullOrEmpty

            $ssms = ConvertTo-SqlWizardStepValue -Step 8 -Value @{ installSsms = 'true' }
            $ssms.installSsms | Should -BeTrue
        }
    }

    It 'Keeps the chosen profiles of step 1 and leaves (none) and empty choices out' {
        $result = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardStepValue -Step 1 -Value @{ topology = 'Standalone'; nodes = @(); profiles = @(' prod-id ', '(none)', '', $null) }
        }

        $result['profiles'] | Should -Be @('prod-id')
        $noChoice = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardStepValue -Step 1 -Value @{ topology = 'Standalone'; nodes = @() }
        }
        $noChoice.ContainsKey('profiles') | Should -BeFalse
    }

    It 'Keeps only the ticked custom steps of step 9 with typed parameter values' {
        $result = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardStepValue -Step 9 -Value @{ customSteps = @(
                    @{ stepVersionId = 'a'; on = $true; mode = ' Handoff '; parameters = @{ Paths = "E:\x`nF:\y"; Count = '3'; Force = 'true'; Text = '  '; Other = 'z' }; parameterTypes = @{ Paths = 'string[]'; Count = 'int'; Force = 'bool'; Text = 'string' } }
                    @{ stepVersionId = 'b'; on = $false; mode = 'Execute' }
                    @{ stepVersionId = 'c'; on = $true }
                ) }
        }

        $result.customSteps.Count | Should -Be 2
        $first = $result.customSteps[0]
        $first.stepVersionId | Should -Be 'a'
        $first.mode | Should -Be 'Handoff'
        $first.parameters['Paths'] | Should -Be @('E:\x', 'F:\y')
        $first.parameters['Count'] | Should -Be 3
        $first.parameters['Force'] | Should -BeTrue
        $first.parameters.ContainsKey('Text') | Should -BeFalse -Because 'an empty value leaves the default of the step'
        $first.parameters['Other'] | Should -Be 'z'
        $result.customSteps[1].mode | Should -BeNullOrEmpty
    }
}
