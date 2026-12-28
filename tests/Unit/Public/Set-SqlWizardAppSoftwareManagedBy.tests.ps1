BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Set-SqlWizardAppSoftwareManagedBy' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-managed-by.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }

    It 'Lets an Administrator hand the software to the customer' {
        $User = 'admin'
        $Roles = @('Administrator')

        (Set-SqlWizardAppSoftwareManagedBy -CustomerId $script:data.ContosoId -ManagedBy Customer -Confirm:$false).SoftwareManagedBy | Should -BeExactly 'Customer'
    }

    It 'Refuses the customer''s Admin role' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        { Set-SqlWizardAppSoftwareManagedBy -CustomerId $script:data.ContosoId -ManagedBy MSP -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
