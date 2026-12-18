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
Describe 'Get-SqlWizardAppSsmsLayoutScript' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-ssms-script.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }
    It 'Asks for the share first, then for the required version, then returns the script' {
        $User = 'admin'
        $Roles = @('Administrator')
        $customer = Get-SqlWizardAppCustomer | Select-Object -First 1

        { Get-SqlWizardAppSsmsLayoutScript -CustomerId $customer.Id } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*SSMS layout share*'
        $null = Set-SqlWizardAppSsmsLayout -CustomerId $customer.Id -Path '\\fs\media\SSMS' -Confirm:$false
        { Get-SqlWizardAppSsmsLayoutScript -CustomerId $customer.Id } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*required SSMS version*'
        $null = Set-SqlWizardAppSsmsVersion -Version '22.13.2' -Confirm:$false

        $layoutScript = Get-SqlWizardAppSsmsLayoutScript -CustomerId $customer.Id
        $layoutScript.FileName | Should -Be "Update-SsmsLayout-$($customer.Name).ps1"
        $layoutScript.Content | Should -Match ([regex]::Escape("`$Path = '\\fs\media\SSMS'"))
        $layoutScript.Content | Should -Match ([regex]::Escape("`$RequiredVersion = '22.13.2'"))
    }

    It 'Refuses an author' {
        $User = 'admin'
        $Roles = @('Administrator')
        $customer = Get-SqlWizardAppCustomer | Select-Object -First 1
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Get-SqlWizardAppSsmsLayoutScript -CustomerId $customer.Id } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
