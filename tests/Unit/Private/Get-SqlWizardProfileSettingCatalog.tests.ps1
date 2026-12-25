BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Get-SqlWizardProfileSettingCatalog' -Tag 'Unit' {
    It 'Describes every wizard answer once, in step order' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $catalog = @(Get-SqlWizardProfileSettingCatalog)

            ($catalog.Name | Sort-Object) | Should -Be (@(Get-SqlWizardAnswerName) + 'mediaMode' | Sort-Object)
            $catalog.Step | Should -Be ($catalog.Step | Sort-Object)
            $catalog.Kind | Where-Object -FilterScript { $_ -notin 'Text', 'Choice', 'ChoiceList', 'List', 'Boolean', 'Integer', 'Account' } | Should -BeNullOrEmpty
        }
    }

    It 'Offers the media mode as a choice of step 2, and every entry has help and a step title' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $mediaMode = Get-SqlWizardProfileSettingCatalog -Name 'mediaMode'

            $mediaMode.Step | Should -Be 2
            $mediaMode.Kind | Should -Be 'Choice'
            $mediaMode.Choices | Should -Be @('Copy', 'CredSsp')
            @(Get-SqlWizardProfileSettingCatalog).Count | Should -Be 32
            @(Get-SqlWizardProfileSettingCatalog | Where-Object -FilterScript { -not $_.Help -or -not $_.StepTitle }) | Should -BeNullOrEmpty
        }
    }

    It 'Returns the entry of one setting by name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $setting = Get-SqlWizardProfileSettingCatalog -Name 'edition'

            $setting.Step | Should -Be 2
            $setting.Kind | Should -Be 'Choice'
            $setting.Choices | Should -Contain 'Enterprise'
            Get-SqlWizardProfileSettingCatalog -Name 'colour' | Should -BeNullOrEmpty
        }
    }
}