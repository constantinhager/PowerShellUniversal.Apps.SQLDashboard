BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAnswerName' -Tag 'Unit' {
    It 'Lists each answer once and covers every answer of a complete definition' {
        $names = InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-SqlWizardAnswerName }

        @($names | Select-Object -Unique).Count | Should -Be @($names).Count
        foreach ($key in (New-SqlWizardTestAnswers).Keys) {
            $key | Should -BeIn $names
        }
    }
}
