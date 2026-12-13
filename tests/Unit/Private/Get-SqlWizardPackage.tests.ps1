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
Describe 'Get-SqlWizardPackage' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'get-package.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Download'
        $script:packages = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            Add-SqlWizardPackage -Context $Data.ContosoAuthor -DefinitionVersionId $Version.Id -ContentHash ('01' * 32) -GeneratorVersion '0.2.0' -FilePath 'first.zip'
            Add-SqlWizardPackage -Context $Data.ContosoAuthor -DefinitionVersionId $Version.Id -ContentHash ('02' * 32) -GeneratorVersion '0.2.0' -FilePath 'second.zip'
        })
    }

    It 'Returns the packages of a version newest first to a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            (Get-SqlWizardPackage -Context $Data.ContosoReader -DefinitionVersionId $Version.Id).FilePath | Should -Be @('second.zip', 'first.zip')
        }
    }

    It 'Returns one package by ID' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:packages[0].Id } -ScriptBlock {
            param ($Data, $Id)
            (Get-SqlWizardPackage -Context $Data.ContosoReader -Id $Id).FilePath | Should -Be 'first.zip'
        }
    }
}
