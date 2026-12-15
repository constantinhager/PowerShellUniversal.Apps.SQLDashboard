BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardStepValue' -Tag 'Unit' {
    It 'Trims text, reads numbers and volumes, and turns empty fields into $null' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $value = @{
                topology = 'Standalone'
                domain   = ' contoso.com '
                nodes    = @(
                    @{ ComputerName = ' SQL01 '; MemoryGB = '32'; LogicalCores = ''; Volumes = 'S=40, t:=100; L' }
                )
            }

            $result = ConvertTo-SqlWizardStepValue -Step 1 -Value $value

            $result.domain | Should -Be 'contoso.com'
            $result.nodes[0].ComputerName | Should -Be 'SQL01'
            $result.nodes[0].MemoryGB | Should -Be 32
            $result.nodes[0].MemoryGB | Should -BeOfType [int]
            $result.nodes[0].LogicalCores | Should -BeNullOrEmpty
            $result.nodes[0].Volumes.Letter | Should -Be @('S', 't', 'L')
            $result.nodes[0].Volumes.SizeGB[0..1] | Should -Be @(40, 100)
            $result.nodes[0].Volumes[2].SizeGB | Should -BeNullOrEmpty
        }
    }

    It 'Keeps a number it cannot read as text, so validation reports it' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $result = ConvertTo-SqlWizardStepValue -Step 1 -Value @{ nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '32 GB' }) }

            $result.nodes[0].MemoryGB | Should -Be '32 GB'
            Test-SqlWizardDefinition -Topology 'Standalone' -SqlVersion '' -Answers @{ domain = 'contoso.com' } -Node $result.nodes -SupportedSqlVersion @() -Step 1 |
                Select-Object -ExpandProperty Message | Should -Be 'Enter a whole number.'
        }
    }

    It 'Returns <Expected> as the instance name for <Type>' -ForEach @(
        @{ Type = 'Default'; Name = 'IGNORED'; Expected = 'MSSQLSERVER' }
        @{ Type = 'Named'; Name = ' SALES '; Expected = 'SALES' }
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
}
