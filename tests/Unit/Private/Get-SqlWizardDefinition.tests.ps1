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

    It 'Reports a definition without a saved version as Draft' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $draft = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Draft' -Owner 'DBA team'

            $result = Get-SqlWizardDefinition -Context $Data.ContosoReader -Id $draft.Id
            $result.Status | Should -Be 'Draft'
            $result.Topology | Should -BeNullOrEmpty
            $result.LastPackageAt | Should -BeNullOrEmpty
        }
    }

    It 'Reports Saved for a saved version and Generated once that version has a package' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            $before = Get-SqlWizardDefinition -Context $Data.ContosoReader -Id $Version.DefinitionId
            $before.Status | Should -Be 'Saved'
            $before.Topology | Should -Be 'Standalone'

            $package = Add-SqlWizardPackage -Context $Data.ContosoAuthor -DefinitionVersionId $Version.Id -ContentHash ('ab' * 32) -GeneratorVersion '0.2.0' -FilePath 'p.zip'

            $after = Get-SqlWizardDefinition -Context $Data.ContosoReader -Id $Version.DefinitionId
            $after.Status | Should -Be 'Generated'
            $after.LastPackageVersion | Should -Be 1
            $after.LastPackageAt | Should -Be $package.CreatedAt
        }
    }

    It 'Returns only the definitions of the given customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardDefinition -Context $Data.Admin -CustomerId $Data.FabrikamId).Name | Should -Be 'SQL-Fabrikam'
        }
    }
}
