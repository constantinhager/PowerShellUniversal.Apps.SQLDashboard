BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PowerShell Universal is not installed on build agents; stub Get-UDElement so it can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'Get-UDElement') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding()]
                param ($Id, $Property)
                throw 'Not mocked.'
            }
            $commandName
        }
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAppStepInput' -Tag 'Unit' {
    BeforeEach {
        # Field values of the page, keyed by element ID.
        $script:fields = @{
            'wizard-topology'               = @{ value = 'Standalone' }
            'wizard-domain'                 = @{ value = 'contoso.com' }
            'wizard-node-0-computerName'    = @{ value = 'SQL01' }
            'wizard-node-0-memoryGB'        = @{ value = '32' }
            'wizard-node-0-logicalCores'    = @{ value = '8' }
            'wizard-volume-0-D'             = @{ value = '100' }
            'wizard-volume-1-L'             = @{ value = '20' }
            'wizard-checkAllocationUnit'    = @{ checked = $true }
            'wizard-node-1-computerName'    = @{ value = 'SQL02' }
            'wizard-feature-Engine'         = @{ checked = $true }
            'wizard-feature-Replication'    = @{ checked = $false }
            'wizard-feature-FullText'       = @{ checked = $true }
            'wizard-instanceType'           = @{ value = 'Named' }
            'wizard-instanceName'           = @{ value = 'SALES' }
            'wizard-collation'              = @{ value = 'Latin1_General_CI_AS' }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-UDElement -MockWith { $script:fields[$Id] }
    }

    It 'Reads topology, domain, and one record per node row of step 1' {
        $result = Get-SqlWizardAppStepInput -Step 1 -NodeCount 2

        $result.domain | Should -Be 'contoso.com'
        $result.nodes.Count | Should -Be 2
        $result.nodes[0].MemoryGB | Should -Be '32'
        $result.nodes[1].ComputerName | Should -Be 'SQL02'
        $result.nodes[1].ContainsKey('Volumes') | Should -BeFalse
    }

    It 'Reads the checked features and the instance fields of step 3' {
        $result = Get-SqlWizardAppStepInput -Step 3

        $result.features | Should -Be @('Engine', 'FullText')
        $result.instanceType | Should -Be 'Named'
        $result.instanceName | Should -Be 'SALES'
    }

    It 'Reads one row per node with one size per drive letter for step 5' {
        $result = Get-SqlWizardAppStepInput -Step 5 -NodeCount 2 -VolumeLetter 'D', 'L'

        $result.nodeVolumes.Count | Should -Be 2
        $result.nodeVolumes[0].D | Should -Be '100'
        $result.nodeVolumes[0].L | Should -BeNullOrEmpty
        $result.nodeVolumes[1].L | Should -Be '20'
        $result.checkAllocationUnit | Should -BeTrue
    }

    It 'Reads the check boxes of step 6 as flags and the checked tools of step 8' {
        $script:fields['wizard-tcpPort'] = @{ value = '1433' }
        $script:fields['wizard-openFirewall'] = @{ checked = $true }
        $script:fields['wizard-tool-WhoIsActive'] = @{ checked = $true }
        $script:fields['wizard-installSsms'] = @{ checked = $true }

        $network = Get-SqlWizardAppStepInput -Step 6
        $configuration = Get-SqlWizardAppStepInput -Step 8

        $network.openFirewall | Should -BeTrue
        $network.registerSpn | Should -BeFalse
        $configuration.optionalTools | Should -Be @('WhoIsActive')
        $configuration.installSsms | Should -BeTrue
    }

    It 'Reads the profile choice of step 1 per layer, in layer order' {
        $script:fields['wizard-profile-env'] = @{ value = 'prod-id' }
        $script:fields['wizard-profile-app'] = @{ value = '(none)' }

        $stepInput = Get-SqlWizardAppStepInput -Step 1 -NodeCount 1 -ProfileLayerId 'env', 'app'

        $stepInput['profiles'] | Should -Be @('prod-id', '(none)')
        (Get-SqlWizardAppStepInput -Step 1 -NodeCount 1).ContainsKey('profiles') | Should -BeFalse
    }

    It 'Reads the tick, mode, and parameters of the custom steps of step 9, and keeps stored values of hidden fields' {
        $script:fields['step9-First-on'] = @{ checked = $true }
        $script:fields['step9-First-mode'] = @{ value = 'Handoff' }
        $script:fields['step9-First-param-Text'] = @{ value = 'hello' }
        $script:fields['step9-First-param-Force'] = @{ checked = $true }
        $script:fields['step9-Old-on'] = @{ checked = $true }
        $fields = @(
            [pscustomobject]@{ Name = 'First'; Id = 'v1'; Selected = $true; Parameters = @([pscustomobject]@{ Name = 'Text'; Type = 'string' }, [pscustomobject]@{ Name = 'Force'; Type = 'bool' }) }
            [pscustomobject]@{ Name = 'Old'; Id = 'v0'; Selected = $false; Parameters = @(@{ Name = 'Count'; Type = 'int' }); Mode = 'Verify'; Values = @{ Count = 4 } }
            [pscustomobject]@{ Name = 'New'; Id = 'v2'; Selected = $false; Parameters = @() }
        )

        $stepInput = Get-SqlWizardAppStepInput -Step 9 -CustomStep $fields

        $stepInput.customSteps.Count | Should -Be 3
        $stepInput.customSteps[0].on | Should -BeTrue
        $stepInput.customSteps[0].mode | Should -Be 'Handoff'
        $stepInput.customSteps[0].parameters['Text'] | Should -Be 'hello'
        $stepInput.customSteps[0].parameters['Force'] | Should -BeTrue
        $stepInput.customSteps[0].parameterTypes['Force'] | Should -Be 'bool'
        $stepInput.customSteps[1].mode | Should -Be 'Verify'
        $stepInput.customSteps[1].parameters['Count'] | Should -Be 4
        $stepInput.customSteps[2].on | Should -BeFalse
    }
}
