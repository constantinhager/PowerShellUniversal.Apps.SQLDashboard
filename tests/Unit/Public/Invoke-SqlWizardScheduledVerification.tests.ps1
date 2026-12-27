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
Describe 'Invoke-SqlWizardScheduledVerification' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Checks all definitions as the PSU schedule and records the run' {
        $data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'scheduled.db')

        $result = Invoke-SqlWizardScheduledVerification -DatabasePath $data.DatabasePath

        $result.Checked | Should -Be 0
        Get-SqlWizardTestRowCount -DatabasePath $data.DatabasePath -Table VerificationRun | Should -Be 1
    }
}
