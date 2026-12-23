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
Describe 'Initialize-SqlWizardStepLibrary' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'initialize.db')
        $script:cache = Join-Path -Path $TestDrive -ChildPath 'cache'
    }

    It 'Registers the built-in source and imports the sample module, enabled for no customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache } -ScriptBlock {
            param ($Data, $Cache)
            $result = @(Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $Cache -Confirm:$false)
            $result.Status | Should -Be @('Imported', 'Imported')
            @($result.ModuleName | Sort-Object -Unique) | Should -Be @('SqlInstallSteps.Sample')
            @($result.Version | Sort-Object) | Should -Be @('1.0.0', '1.0.1')
            Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Sample\1.0.0\Steps\MarkerFile\MarkerFile.ps1' | Should -Exist
            Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Sample\1.0.1\Steps\MarkerFile\MarkerFile.ps1' | Should -Exist
            @((Get-SqlWizardStepLibrary -Context $Data.Admin).ImportedBy | Sort-Object -Unique) | Should -Be @('SqlInstallWizard')
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table 'CustomerStep' | Should -Be 0
    }

    It 'Changes nothing on a second run' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Cache = $script:cache } -ScriptBlock {
            param ($Data, $Cache)
            @(Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $Cache -Confirm:$false) | Should -BeNullOrEmpty
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table 'StepSource' | Should -Be 1
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table 'StepModuleVersion' | Should -Be 2
    }
}