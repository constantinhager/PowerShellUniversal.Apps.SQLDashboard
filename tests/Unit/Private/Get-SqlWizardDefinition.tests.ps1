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
Describe 'Get-SqlWizardDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'get-definition.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Saved'
        $null = New-SqlWizardTestDefinitionVersion -Context $script:data.FabrikamAuthor -CustomerId $script:data.FabrikamId -Name 'SQL-Fabrikam'
    }

    It 'Returns the latest saved version number of a definition' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $Id)
            (Get-SqlWizardDefinition -Context $Data.ContosoReader -Id $Id).LatestVersion | Should -Be 1
        }
    }

    It 'Returns only the definitions of the given customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardDefinition -Context $Data.Admin -CustomerId $Data.FabrikamId).Name | Should -Be 'SQL-Fabrikam'
        }
    }
}
