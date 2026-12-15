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
Describe 'Get-SqlWizardAppDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'appdefinitions.db')
        $script:contosoVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Payroll'
        $script:fabrikamVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.FabrikamAuthor -CustomerId $script:data.FabrikamId -Name 'Crm'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Returns the definitions of the user''s customer with the latest version' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $definitions = @(Get-SqlWizardAppDefinition)

        $definitions.Name | Should -Be @('Payroll')
        $definitions[0].LatestVersion | Should -Be 1
        $definitions[0].Permission | Should -Be 'Author'
    }

    It 'Hides another customer''s definition, also when asked for its ID' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        Get-SqlWizardAppDefinition -Id $script:contosoVersion.DefinitionId | Should -BeNullOrEmpty
        Get-SqlWizardAppDefinition -CustomerId $script:data.ContosoId | Should -BeNullOrEmpty
        (Get-SqlWizardAppDefinition).Name | Should -Be @('Crm')
    }

    It 'Returns every definition to an administrator, filtered by customer on request' {
        $User = 'admin'
        $Roles = @('Administrator')

        (Get-SqlWizardAppDefinition).Name | Should -Be @('Payroll', 'Crm')
        (Get-SqlWizardAppDefinition -CustomerId $script:data.FabrikamId).Name | Should -Be @('Crm')
    }
}
