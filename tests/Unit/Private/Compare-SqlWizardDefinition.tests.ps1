BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Compare-SqlWizardDefinition' -Tag 'Unit' {
    BeforeAll {
        $script:previous = [pscustomobject]@{
            Topology   = 'Standalone'
            SqlVersion = '2022'
            Answers    = @{ maxMemoryMB = 57344; collation = 'Latin1_General_CI_AS'; tcpPort = 1433 }
            Nodes      = @(@{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 40 }) })
        }
    }

    It 'Returns nothing when both states are equal' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $script:previous } -ScriptBlock {
            param ($Previous)
            @(Compare-SqlWizardDefinition -Previous $Previous -Current $Previous).Count | Should -Be 0
        }
    }

    It 'Lists changed, added, and removed answers and nodes' {
        $current = [pscustomobject]@{
            Topology   = 'Standalone'
            SqlVersion = '2022'
            Answers    = @{ maxMemoryMB = 58368; collation = 'Latin1_General_CI_AS'; maxDop = 4 }
            Nodes      = @(
                @{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 80 }) }
                @{ ComputerName = 'SQL02'; MemoryGB = 64; LogicalCores = 8; Volumes = @() }
            )
        }

        $changes = InModuleScope -ModuleName $script:moduleName -Parameters @{ Previous = $script:previous; Current = $current } -ScriptBlock {
            param ($Previous, $Current)
            Compare-SqlWizardDefinition -Previous $Previous -Current $Current
        }

        $changes | Should -Contain '~ maxMemoryMB 57344 -> 58368'
        $changes | Should -Contain '+ maxDop 4'
        $changes | Should -Contain '- tcpPort 1433'
        $changes | Should -Contain '+ node SQL02'
        @($changes | Where-Object -FilterScript { $_ -like '~ node SQL01 *' }).Count | Should -Be 1
    }
}
