BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
}

# Get-SqlWizardAppVerification is tested with Re-run verification in Invoke-SqlWizardAppVerification.tests.ps1.
Describe 'Get-SqlWizardAppVerification' -Tag 'Unit' {
    It 'Is covered by Invoke-SqlWizardAppVerification.tests.ps1' {
        Join-Path -Path $PSScriptRoot -ChildPath 'Invoke-SqlWizardAppVerification.tests.ps1' | Should -Exist
    }
}
