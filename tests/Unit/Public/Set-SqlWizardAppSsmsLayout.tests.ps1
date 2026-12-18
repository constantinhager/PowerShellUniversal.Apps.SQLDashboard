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
Describe 'Set-SqlWizardAppSsmsLayout' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-ssms-layout.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }
    It 'Sets the share of a customer for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')
        $customer = Get-SqlWizardAppCustomer | Select-Object -First 1

        (Set-SqlWizardAppSsmsLayout -CustomerId $customer.Id -Path '\\fs\media\SSMS' -Confirm:$false).SsmsLayoutPath | Should -Be '\\fs\media\SSMS'
        (Get-SqlWizardAppCustomer | Where-Object -Property Id -EQ $customer.Id).SsmsLayoutPath | Should -Be '\\fs\media\SSMS'
    }

    It 'Refuses an author' {
        $User = 'admin'
        $Roles = @('Administrator')
        $customer = Get-SqlWizardAppCustomer | Select-Object -First 1
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Set-SqlWizardAppSsmsLayout -CustomerId $customer.Id -Path '\\fs\media\SSMS' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
