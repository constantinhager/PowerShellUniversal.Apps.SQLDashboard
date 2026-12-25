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
Describe 'Get-SqlWizardBaselineProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'baseline-get.db')
    }

    It 'Returns the seeded baseline with no settings to any caller' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $baseline = Get-SqlWizardBaselineProfile -Context $Data.NoCustomer
            $baseline.PSObject.TypeNames | Should -Contain 'SqlWizard.BaselineProfile'
            $baseline.Settings | Should -BeOfType ([hashtable])
            $baseline.Settings.Count | Should -Be 0
            $baseline.UpdatedBy | Should -Be 'seed'
        }
    }
}