BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardDraftState' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'draft-state.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Vers'
    }

    It 'Starts a new definition with the defaults at step 1' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-New' -Owner 'DBA team'

            $state = Get-SqlWizardDraftState -Context $Data.ContosoAuthor -DefinitionId $definition.Id

            $state.Source | Should -Be 'New'
            $state.CurrentStep | Should -Be 1
            $state.Topology | Should -Be 'Standalone'
            $state.Answers.features | Should -Be @('Engine')
            $state.Answers.instanceName | Should -Be 'MSSQLSERVER'
            $state.Permission | Should -Be 'Author'
        }
    }

    It 'Starts from the latest saved version when the user has no draft' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            $state = Get-SqlWizardDraftState -Context $Data.ContosoReader -DefinitionId $Version.DefinitionId

            $state.Source | Should -Be 'Version'
            $state.SqlVersion | Should -Be '2022'
            $state.Nodes[0].ComputerName | Should -Be 'SQL-Vers-N1'
            $state.Answers.edition | Should -Be 'Developer'
            $state.Permission | Should -Be 'Read'
            $state.ComputedDefaults[0].MaxDop | Should -Be 8
            $state.ComputedDefaults[0].MaxMemoryMB | Should -BeGreaterThan 0
        }
    }

    It 'Leaves the computed defaults empty for a node fact typed as text' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Version.DefinitionId -CurrentStep 1 -Answers @{ topology = 'Standalone'; nodes = @(@{ ComputerName = 'SQL01'; MemoryGB = '32 GB'; LogicalCores = 4 }); answers = @{} } -Confirm:$false

            $computed = (Get-SqlWizardDraftState -Context $Data.ContosoAuthor -DefinitionId $Version.DefinitionId).ComputedDefaults[0]

            $computed.MaxMemoryMB | Should -BeNullOrEmpty
            $computed.MaxDop | Should -Be 4
        }
    }

    It 'Returns the user''s own draft with its step' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Version.DefinitionId -CurrentStep 3 -Answers @{ topology = 'Standalone'; sqlVersion = '2019'; nodes = @(); answers = @{ edition = 'Standard' } } -Confirm:$false

            $state = Get-SqlWizardDraftState -Context $Data.ContosoAuthor -DefinitionId $Version.DefinitionId

            $state.Source | Should -Be 'Draft'
            $state.CurrentStep | Should -Be 3
            $state.SqlVersion | Should -Be '2019'
            $state.Answers.edition | Should -Be 'Standard'
        }
    }

    It 'Reports a definition of another customer as not found' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            { Get-SqlWizardDraftState -Context $Data.FabrikamAuthor -DefinitionId $Version.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
