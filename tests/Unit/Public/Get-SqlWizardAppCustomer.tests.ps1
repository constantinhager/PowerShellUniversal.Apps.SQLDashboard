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
Describe 'Get-SqlWizardAppCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'appcustomers.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Returns every customer with its roles for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customers = @(Get-SqlWizardAppCustomer)

        $customers.Name | Should -Be @('Contoso', 'Fabrikam')
        ($customers | Where-Object -FilterScript { $_.Name -eq 'Contoso' }).Roles.RoleName | Should -Be @('Contoso-Author', 'Contoso-Reader')
    }

    It 'Returns only the own customer, with the user''s permission' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $customers = @(Get-SqlWizardAppCustomer)

        $customers.Name | Should -Be @('Contoso')
        $customers[0].Permission | Should -Be 'Read'
    }

    It 'Returns nothing to a user without a customer role' {
        $User = 'dave'
        $Roles = @('SqlWizard-User')

        Get-SqlWizardAppCustomer | Should -BeNullOrEmpty
    }

    It 'Takes the user only from the app, never from a parameter' {
        (Get-Command -Name Get-SqlWizardAppCustomer).Parameters.Keys | Should -Not -Contain 'UserName'
        & {
            $User = $null
            { Get-SqlWizardAppCustomer } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
