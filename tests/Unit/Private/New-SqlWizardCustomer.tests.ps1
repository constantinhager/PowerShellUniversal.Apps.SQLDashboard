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
Describe 'New-SqlWizardCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'customer.db')
    }

    It 'Adds a customer for an administrator' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $customer = New-SqlWizardCustomer -Context $Data.Admin -Name 'Northwind'

            $customer.Name | Should -Be 'Northwind'
            $customer.Permission | Should -Be 'Author'
            [guid]::Parse($customer.Id) | Should -Not -BeNullOrEmpty
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardCustomer -Context $Data.ContosoAuthor -Name 'Tailspin' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Adds the customer roles in the same transaction' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $customer = New-SqlWizardCustomer -Context $Data.Admin -Name 'Adatum' -Role @(
                @{ RoleName = 'Adatum-Reader'; Permission = 'Read'; IdentityGroup = 'LAB\Adatum-Readers' }
                @{ RoleName = 'Adatum-Author'; Permission = 'Author'; IdentityGroup = 'LAB\Adatum-Authors' }
            )
            $author = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Adatum-Author' -DatabasePath $Data.DatabasePath

            (Get-SqlWizardCustomer -Context $author).Id | Should -Be $customer.Id
            (Get-SqlWizardCustomer -Context $author).Permission | Should -Be 'Author'
        }
    }

    It 'Leaves no customer behind when a role cannot be written' {
        $before = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            # Contoso-Author exists already, and role names are unique.
            { New-SqlWizardCustomer -Context $Data.Admin -Name 'Litware' -Role @(@{ RoleName = 'Contoso-Author'; Permission = 'Author'; IdentityGroup = 'LAB\X' }) } | Should -Throw '*UNIQUE constraint failed*'
        }

        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer | Should -Be $before
    }

    It 'Refuses a role without a valid permission before writing anything' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardCustomer -Context $Data.Admin -Name 'Proseware' -Role @(@{ RoleName = 'Proseware-Owner'; Permission = 'Owner'; IdentityGroup = 'LAB\X' }) } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Refuses a name that exists in another case' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardCustomer -Context $Data.Admin -Name 'contoso' } | Should -Throw '*UNIQUE constraint failed*'
        }
    }
}
