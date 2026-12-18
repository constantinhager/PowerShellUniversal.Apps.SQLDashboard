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

            ($catalog.Name | Sort-Object) | Should -Be (@(Get-SqlWizardAnswerName) | Sort-Object)
            $catalog.Step | Should -Be ($catalog.Step | Sort-Object)
            $catalog.Kind | Where-Object -FilterScript { $_ -notin 'Text', 'Choice', 'ChoiceList', 'List', 'Boolean', 'Integer', 'Account' } | Should -BeNullOrEmpty
        }
    }

    It 'Gives a site what changes with the place and an environment the rest' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $site = @(Get-SqlWizardProfileSettingCatalog -Kind Site).Name
            $environment = @(Get-SqlWizardProfileSettingCatalog -Kind Environment).Name

            $site | Should -Be @('domain', 'mediaPath', 'updatePath', 'engineAccount', 'agentAccount', 'sysadminGroups', 'tlsThumbprint')
            $environment.Count | Should -Be 23
            $environment | Where-Object -FilterScript { $_ -in $site } | Should -BeNullOrEmpty
            @(Get-SqlWizardProfileSettingCatalog -Kind Baseline).Count | Should -Be 30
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