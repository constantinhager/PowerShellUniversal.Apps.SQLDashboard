BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Get-SqlWizardStepManifestRule' -Tag 'Unit' {
    It 'Returns the allowed values of a step manifest' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $rule = Get-SqlWizardStepManifestRule
            'SqlInstallSteps.Contoso' | Should -Match $rule.ModuleNamePattern
            'Contoso' | Should -Not -Match $rule.ModuleNamePattern
            '1.2.3' | Should -Match $rule.VersionPattern
            '1.2' | Should -Not -Match $rule.VersionPattern
            $rule.Topologies | Should -Be @('Standalone', 'FCI', 'AG', 'AGOnFCI')
            $rule.RequiredFields | Should -Contain 'Idempotent'
        }
    }

    It 'Names the built-in steps of the package template, which DependsOn may name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $rule = Get-SqlWizardStepManifestRule
            $rule.BuiltInSteps | Should -Contain 'Instance'
            $rule.BuiltInSteps.Count | Should -BeGreaterThan 5
        }
    }
}