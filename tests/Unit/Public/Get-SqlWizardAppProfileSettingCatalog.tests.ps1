BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Get-SqlWizardAppProfileSettingCatalog' -Tag 'Unit' {
    It 'Returns one entry per wizard answer for any signed-in user' {
        $User = 'dave'
        $Roles = @('SqlWizard-User')

        $catalog = @(Get-SqlWizardAppProfileSettingCatalog)

        $catalog.Count | Should -Be 31
        ($catalog | Where-Object -Property Name -EQ 'tcpPort').Kind | Should -Be 'Integer'
    }
}