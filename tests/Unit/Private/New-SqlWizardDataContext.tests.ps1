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
Describe 'New-SqlWizardDataContext' -Tag 'Unit' {
    It 'Marks a caller with the Administrator role as administrator' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $context = New-SqlWizardDataContext -UserName 'admin' -Role 'SqlWizard-User', 'Administrator'

            $context.IsAdministrator | Should -BeTrue
            $context.Roles | Should -HaveCount 2
        }
    }

    It 'Treats a caller with only customer roles as a normal user' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $context = New-SqlWizardDataContext -UserName 'alice' -Role 'SqlWizard-User', 'Contoso-Author'

            $context.IsAdministrator | Should -BeFalse
        }
    }
}
