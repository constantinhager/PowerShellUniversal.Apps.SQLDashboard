BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardTopology' -Tag 'Unit' {
    It 'Accepts several independent standalone nodes with virtual accounts' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $answers = @{ engineAccount = @{ type = 'Virtual' }; agentAccount = @{ type = 'Virtual' } }

            Test-SqlWizardTopology -Topology Standalone -Answers $answers -Node @(@{ ComputerName = 'SQL1' }, @{ ComputerName = 'SQL2' }) | Should -BeNullOrEmpty
        }
    }

    It 'Refuses virtual accounts for <Topology>' -ForEach @(
        @{ Topology = 'FCI' }
        @{ Topology = 'AG' }
        @{ Topology = 'AGOnFCI' }
    ) {
        $errors = InModuleScope -ModuleName $script:moduleName -Parameters @{ Topology = $Topology } -ScriptBlock {
            param ($Topology)
            $answers = @{ engineAccount = @{ type = 'Virtual' }; agentAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlag$' } }
            Test-SqlWizardTopology -Topology $Topology -Answers $answers -Node @(@{ ComputerName = 'SQL1' }, @{ ComputerName = 'SQL2' })
        }

        ($errors | Where-Object -Property Step -EQ 4).Field | Should -Be 'engineAccount.type'
        ($errors | Where-Object -Property Step -EQ 1).Message | Should -BeLike '*phase 3*'
    }

    It 'Reports a missing node and duplicate computer names' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            (Test-SqlWizardTopology -Topology Standalone -Answers @{} -Node @()).Message | Should -BeLike '*at least one node*'
            (Test-SqlWizardTopology -Topology Standalone -Answers @{} -Node @(@{ ComputerName = 'SQL1' }, @{ ComputerName = 'sql1' })).Message | Should -BeLike '*more than once*'
        }
    }
}
