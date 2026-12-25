BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
}

AfterAll {
    if ($script:originalPath) {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardAppRequestCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'apprequestcustomer.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    It 'Lists the customer of a member who has only the owner team role' {
        $User = 'adteam1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-AD')

        $customer = Get-SqlWizardAppRequestCustomer
        $customer.Name | Should -BeExactly 'Contoso'
        $customer.TeamNames | Should -Be @('AD')
        $customer.OpenRequests | Should -Be 2
    }
}
