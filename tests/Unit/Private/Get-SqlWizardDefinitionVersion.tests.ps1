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
Describe 'Get-SqlWizardDefinitionVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'get-version.db')
        $script:first = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Versions'
        $null = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:first.DefinitionId; Answers = (New-SqlWizardTestAnswers) } -ScriptBlock {
            param ($Data, $Id, $Answers)
            Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Id -Topology Standalone -SqlVersion '2025' -Answers $Answers -Node @(@{ ComputerName = 'SQL-Versions-N1' })
        }
    }

    It 'Returns the versions of a definition newest first' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:first.DefinitionId } -ScriptBlock {
            param ($Data, $Id)
            (Get-SqlWizardDefinitionVersion -Context $Data.ContosoReader -DefinitionId $Id).Version | Should -Be @(2, 1)
        }
    }

    It 'Returns one version by definition and number, with its answers and nodes' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:first.DefinitionId } -ScriptBlock {
            param ($Data, $Id)
            $version = Get-SqlWizardDefinitionVersion -Context $Data.ContosoReader -DefinitionId $Id -Version 1

            $version.SqlVersion | Should -Be '2022'
            $version.Answers.instanceName | Should -Be 'MSSQLSERVER'
            $version.Nodes[0].Volumes[0].Letter | Should -Be 'S'
            $version.Nodes[0].LogicalCores | Should -Be 8
        }
    }
}
