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
Describe 'Get-SqlWizardDefinitionDraft' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'get-draft.db')
        $script:definitionId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Draft' -Owner 'x'
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $definition.Id -CurrentStep 4 -Answers @{ nodes = @(@{ name = 'SQL1' }); collation = 'Latin1_General_CI_AS' }
            $definition.Id
        }
    }

    It 'Returns nested answers as hashtables and arrays' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            $draft = Get-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id

            $draft.CurrentStep | Should -Be 4
            $draft.Answers | Should -BeOfType [System.Collections.IDictionary]
            $draft.Answers.nodes[0].name | Should -Be 'SQL1'
        }
    }

    It 'Returns nothing to another user of the same customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            Get-SqlWizardDefinitionDraft -Context $Data.ContosoReader -DefinitionId $Id | Should -BeNullOrEmpty
        }
    }
}
