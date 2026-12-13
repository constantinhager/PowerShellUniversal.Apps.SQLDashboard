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

    It 'Refuses a name that exists in another case' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardCustomer -Context $Data.Admin -Name 'contoso' } | Should -Throw '*UNIQUE constraint failed*'
        }
    }
}
