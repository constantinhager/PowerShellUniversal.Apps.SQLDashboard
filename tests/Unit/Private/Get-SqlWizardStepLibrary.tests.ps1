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
Describe 'Get-SqlWizardStepLibrary' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'library.db')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath (Join-Path -Path $TestDrive -ChildPath 'cache') -Confirm:$false
        }
    }

    It 'Lists the sample module with its step and manifest fields' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $modules = @(Get-SqlWizardStepLibrary -Context $Data.Admin)
            @($modules.Version | Sort-Object) | Should -Be @('1.0.0', '1.0.1')
            $module = $modules | Where-Object -Property Version -EQ '1.0.0'
            $module.ModuleName | Should -Be 'SqlInstallSteps.Sample'
            $module.SourceKind | Should -Be 'BuiltIn'
            $step = $module.Steps[0]
            $step.Name | Should -Be 'MarkerFile'
            $step.Phase | Should -Be 'PostInstall'
            $step.Topologies | Should -Be @('Standalone', 'FCI', 'AG', 'AGOnFCI')
            $step.Parameters[0]['Name'] | Should -Be 'Text'
            $step.State | Should -BeNullOrEmpty
        }
    }

    It 'Shows a step as Off for a customer until it is enabled (P36)' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardStepLibrary -Context $Data.ContosoReader -CustomerId $Data.ContosoId).Steps[0].State | Should -Be 'Off'
        }
    }

    It 'Refuses a customer the caller cannot read, and the whole library to a non-administrator' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Get-SqlWizardStepLibrary -Context $Data.ContosoReader -CustomerId $Data.FabrikamId } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Get-SqlWizardStepLibrary -Context $Data.ContosoReader } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}