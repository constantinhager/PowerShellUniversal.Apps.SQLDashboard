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
Describe 'Get-SqlWizardCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'get-customer.db')
    }

    It 'Returns every customer to an administrator, sorted by name' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardCustomer -Context $Data.Admin).Name | Should -Be @('Contoso', 'Fabrikam')
        }
    }

    It 'Returns only the caller''s customers with the caller''s permission' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $customers = @(Get-SqlWizardCustomer -Context $Data.ContosoReader)

            $customers | Should -HaveCount 1
            $customers[0].Name | Should -Be 'Contoso'
            $customers[0].Permission | Should -Be 'Read'
        }
    }

    It 'Returns one customer by ID' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardCustomer -Context $Data.Admin -Id $Data.FabrikamId).Name | Should -Be 'Fabrikam'
        }
    }
}
