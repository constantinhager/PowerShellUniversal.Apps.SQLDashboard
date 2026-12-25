BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
}

# Remove-SqlWizardSigningSecret is tested with the other vault functions in Set-SqlWizardSigningSecret.tests.ps1.
Describe 'Remove-SqlWizardSigningSecret' -Tag 'Unit' {
    It 'Is covered by Set-SqlWizardSigningSecret.tests.ps1' {
        Join-Path -Path $PSScriptRoot -ChildPath 'Set-SqlWizardSigningSecret.tests.ps1' | Should -Exist
    }
}
