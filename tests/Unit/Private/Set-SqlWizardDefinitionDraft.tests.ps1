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
Describe 'Set-SqlWizardDefinitionDraft' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db")
        $script:definitionId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Draft' -Owner 'x').Id
        }
    }

    It 'Replaces the caller''s draft on every save' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id -CurrentStep 1 -Answers @{ topology = 'Standalone' }
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id -CurrentStep 2 -Answers @{ topology = 'AG' }

            $draft = Get-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id
            $draft.CurrentStep | Should -Be 2
            $draft.Answers.topology | Should -Be 'AG'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table DefinitionDraft | Should -Be 1
    }

    It 'Keeps a separate draft for each user' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            Set-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id -CurrentStep 1 -Answers @{ by = 'alice' }
            Set-SqlWizardDefinitionDraft -Context $Data.Admin -DefinitionId $Id -CurrentStep 3 -Answers @{ by = 'admin' }

            (Get-SqlWizardDefinitionDraft -Context $Data.ContosoAuthor -DefinitionId $Id).Answers.by | Should -Be 'alice'
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table DefinitionDraft | Should -Be 2
    }

    It 'Refuses a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:definitionId } -ScriptBlock {
            param ($Data, $Id)
            { Set-SqlWizardDefinitionDraft -Context $Data.ContosoReader -DefinitionId $Id -CurrentStep 1 -Answers @{} } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
