BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardReviewSection' -Tag 'Unit' {
    BeforeAll {
        $script:newConfiguration = {
            param ([string]$ComputerName, [int]$MaxMemoryMB)
            [pscustomobject]@{
                ComputerName = $ComputerName
                Settings     = @{
                    domain        = 'contoso.com'
                    engineAccount = @{ type = 'Virtual' }
                    dataPath      = 'S:\MSSQL\Data'
                    tcpPort       = 1433
                    maxMemoryMB   = $MaxMemoryMB
                    mediaMode     = 'Copy'
                    futureSetting = 'x'
                }
                Origin       = @{
                    domain        = 'Definition'
                    engineAccount = 'Definition'
                    dataPath      = 'Definition'
                    tcpPort       = 'Definition'
                    maxMemoryMB   = 'Computed'
                    mediaMode     = 'Default'
                    futureSetting = 'Baseline'
                }
            }
        }
        $script:nodes = @(
            @{ ComputerName = 'SQL01'; MemoryGB = 8; LogicalCores = 4 }
            @{ ComputerName = 'SQL02'; MemoryGB = 16; LogicalCores = 4 }
        )
    }

    It 'Returns the steps in wizard order with an Other settings section last' {
        $configurations = @(& $script:newConfiguration 'SQL01' 6144)
        $sections = InModuleScope -ModuleName $script:moduleName -Parameters @{ Configuration = $configurations; Node = $script:nodes } -ScriptBlock {
            param ($Configuration, $Node)
            Get-SqlWizardReviewSection -Configuration $Configuration -Node $Node -Topology 'Standalone' -SqlVersion '2022'
        }

        @($sections.Step) | Should -Be @(1, 2, 4, 5, 6, 8, 99)
        $sections[0].Title | Should -Be 'Topology'
        @($sections[0].Rows.Label) | Should -Be @('Topology', 'Node facts', 'Domain')
        $sections[0].Rows[1].Values[0] | Should -Be '8 GB memory, 4 logical cores'
        @($sections[1].Rows.Label) | Should -Be @('SQL Server version', 'Media transfer')
        ($sections | Where-Object Step -EQ 4).Rows[0].Values[0] | Should -Be 'Virtual account'
        ($sections | Where-Object Step -EQ 99).Rows[0].Label | Should -Be 'futureSetting'
    }

    It 'Marks a row Same only when every node has the same value and origin' {
        $configurations = @((& $script:newConfiguration 'SQL01' 6144), (& $script:newConfiguration 'SQL02' 14336))
        $sections = InModuleScope -ModuleName $script:moduleName -Parameters @{ Configuration = $configurations; Node = $script:nodes } -ScriptBlock {
            param ($Configuration, $Node)
            Get-SqlWizardReviewSection -Configuration $Configuration -Node $Node -Topology 'Standalone' -SqlVersion '2022'
        }

        $memory = ($sections | Where-Object Step -EQ 8).Rows | Where-Object Label -EQ 'Max server memory'
        $memory.Same | Should -BeFalse
        @($memory.Values) | Should -Be @('6144 MB', '14336 MB')
        @($memory.Origins) | Should -Be @('Computed', 'Computed')

        $port = ($sections | Where-Object Step -EQ 6).Rows | Where-Object Label -EQ 'TCP port'
        $port.Same | Should -BeTrue

        $facts = $sections[0].Rows | Where-Object Label -EQ 'Node facts'
        $facts.Same | Should -BeFalse
    }
}
