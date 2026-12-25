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
Describe 'Get-SqlWizardExecutionMode' -Tag 'Unit' {
    It 'Keeps per team the mode of the last profile that sets one, with its origin' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $layers = [pscustomobject]@{
                Baseline = @{}
                Profiles = @(
                    [pscustomobject]@{ Origin = 'Environment Prod'; ExecutionModes = @{ AD = 'Handoff'; Network = 'Verify' } }
                    [pscustomobject]@{ Origin = 'Application ERP'; ExecutionModes = @{ ad = 'Execute' } }
                    [pscustomobject]@{ Origin = 'Site Old'; Settings = @{} }
                    [pscustomobject]@{ Origin = 'Site Odd'; ExecutionModes = @{ SQL = 'Handoff'; Cloud = 'Later' } }
                )
            }
            $modes = Get-SqlWizardExecutionMode -Layers $layers
            $modes['AD'].Mode | Should -Be 'Execute'
            $modes['AD'].Origin | Should -Be 'Application ERP'
            $modes['Network'].Mode | Should -Be 'Verify'
            $modes['Network'].Origin | Should -Be 'Environment Prod'
            $modes.ContainsKey('SQL') | Should -BeFalse -Because 'SQL always runs as Execute'
            $modes.ContainsKey('Cloud') | Should -BeFalse -Because 'an unknown mode is ignored'
        }
    }

    It 'Returns nothing without profiles' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            (Get-SqlWizardExecutionMode -Layers $null).Count | Should -Be 0
            (Get-SqlWizardExecutionMode -Layers ([pscustomobject]@{ Baseline = @{}; Profiles = @() })).Count | Should -Be 0
        }
    }
}
