BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# Expected max memory follows the reserve loop of dbatools Test-DbaMaxMemory.
Describe 'Get-SqlWizardComputedDefault' -Tag 'Unit' {
    It 'Computes <MemoryGB> GB and <LogicalCores> cores of <Edition> as max memory <MaxMemoryMB> MB, MAXDOP <MaxDop>, <FileCount> TempDB files' -ForEach @(
        @{ MemoryGB = 2; LogicalCores = 1; Edition = 'Developer'; MaxMemoryMB = 1024; MaxDop = 1; FileCount = 1 }
        @{ MemoryGB = 4; LogicalCores = 2; Edition = 'Developer'; MaxMemoryMB = 2048; MaxDop = 2; FileCount = 2 }
        @{ MemoryGB = 8; LogicalCores = 4; Edition = 'Standard'; MaxMemoryMB = 5120; MaxDop = 4; FileCount = 4 }
        @{ MemoryGB = 16; LogicalCores = 8; Edition = 'Standard'; MaxMemoryMB = 11264; MaxDop = 8; FileCount = 8 }
        @{ MemoryGB = 32; LogicalCores = 16; Edition = 'Enterprise'; MaxMemoryMB = 25600; MaxDop = 8; FileCount = 8 }
        @{ MemoryGB = 64; LogicalCores = 64; Edition = 'Enterprise'; MaxMemoryMB = 54272; MaxDop = 8; FileCount = 8 }
        @{ MemoryGB = 32; LogicalCores = 4; Edition = 'Express'; MaxMemoryMB = 1410; MaxDop = 4; FileCount = 4 }
        @{ MemoryGB = 2; LogicalCores = 2; Edition = 'Express'; MaxMemoryMB = 1024; MaxDop = 2; FileCount = 2 }
    ) {
        $computed = InModuleScope -ModuleName $script:moduleName -Parameters @{ MemoryGB = $MemoryGB; LogicalCores = $LogicalCores; Edition = $Edition } -ScriptBlock {
            param ($MemoryGB, $LogicalCores, $Edition)
            Get-SqlWizardComputedDefault -MemoryGB $MemoryGB -LogicalCores $LogicalCores -Edition $Edition
        }

        $computed.maxMemoryMB | Should -Be $MaxMemoryMB
        $computed.maxDop | Should -Be $MaxDop
        $computed.tempDbFileCount | Should -Be $FileCount
    }

    It 'Leaves every value empty when the node facts are missing' {
        $computed = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Get-SqlWizardComputedDefault -MemoryGB $null -LogicalCores $null -Edition 'Developer'
        }

        $computed.maxMemoryMB | Should -BeNullOrEmpty
        $computed.maxDop | Should -BeNullOrEmpty
        $computed.tempDbFileCount | Should -BeNullOrEmpty
    }
}
