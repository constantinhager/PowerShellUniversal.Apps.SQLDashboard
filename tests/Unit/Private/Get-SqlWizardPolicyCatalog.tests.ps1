BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardPolicyCatalog' -Tag 'Unit' {
    It 'Offers every profile setting plus the memory left for Windows' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $catalog = @(Get-SqlWizardPolicyCatalog)
            $settings = @(Get-SqlWizardProfileSettingCatalog)
            $catalog.Count | Should -Be ($settings.Count + 1)
            ($catalog | Where-Object -Property Name -EQ 'memoryLeftMB').Types | Should -Be @('Range')
        }
    }

    It 'Allows the rule types <Types> for <Name>' -ForEach @(
        @{ Name = 'maxDop'; Types = @('Lock', 'Range', 'Required') }
        @{ Name = 'authenticationMode'; Types = @('Lock', 'Required', 'Forbidden') }
        @{ Name = 'installSsms'; Types = @('Lock') }
        @{ Name = 'sysadminGroups'; Types = @('Lock', 'Required') }
        @{ Name = 'engineAccount'; Types = @('Lock', 'Required', 'Forbidden') }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Name = $Name; Types = $Types } -ScriptBlock {
            param ($Name, $Types)
            (Get-SqlWizardPolicyCatalog -Name $Name).Types | Should -Be $Types
        }
    }

    It 'Offers the account types as the choices of a service account' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            (Get-SqlWizardPolicyCatalog -Name 'engineAccount').Choices | Should -Be @('Gmsa', 'DomainUser', 'Virtual')
        }
    }

    It 'Returns nothing for an unknown setting' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Get-SqlWizardPolicyCatalog -Name 'colour' | Should -BeNullOrEmpty
        }
    }
}
