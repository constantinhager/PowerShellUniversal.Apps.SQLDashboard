BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
}

# Revoke-SqlWizardAppSigningKey is tested with the other key commands in New-SqlWizardAppSigningKey.tests.ps1.
Describe 'Revoke-SqlWizardAppSigningKey' -Tag 'Unit' {
    It 'Is covered by New-SqlWizardAppSigningKey.tests.ps1' {
        Join-Path -Path $PSScriptRoot -ChildPath 'New-SqlWizardAppSigningKey.tests.ps1' | Should -Exist
    }
}
