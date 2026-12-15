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
Describe 'Get-SqlWizardProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layers.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Layers'
    }

    It 'Returns the baseline and no site layers for a definition without a site profile' {
        $layers = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $script:data.ContosoAuthor; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Context, $DefinitionId)
            Get-SqlWizardProfileLayer -Context $Context -DefinitionId $DefinitionId
        }

        $layers.PSObject.TypeNames | Should -Contain 'SqlWizard.ProfileLayer'
        $layers.Site | Should -BeNullOrEmpty
        $layers.Environment | Should -BeNullOrEmpty
        $layers.MediaMode | Should -BeNullOrEmpty
    }
}
