BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
}

# Get-SqlWizardAppSigningKey is tested with the other key commands in New-SqlWizardAppSigningKey.tests.ps1.
Describe 'Get-SqlWizardAppSigningKey' -Tag 'Unit' {
    It 'Is covered by New-SqlWizardAppSigningKey.tests.ps1' {
        Join-Path -Path $PSScriptRoot -ChildPath 'New-SqlWizardAppSigningKey.tests.ps1' | Should -Exist
    }
}
