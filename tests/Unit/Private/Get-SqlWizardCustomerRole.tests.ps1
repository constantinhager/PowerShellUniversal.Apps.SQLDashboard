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
Describe 'Get-SqlWizardCustomerRole' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'roles.db')
    }

    It 'Returns every role for an administrator' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (Get-SqlWizardCustomerRole -Context $Data.Admin).RoleName | Should -Be @('Contoso-Author', 'Contoso-Reader', 'Fabrikam-Author')
        }
    }

    It 'Returns only the roles of the caller''s own customers' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $roles = @(Get-SqlWizardCustomerRole -Context $Data.FabrikamAuthor)

            $roles.RoleName | Should -Be @('Fabrikam-Author')
            Get-SqlWizardCustomerRole -Context $Data.FabrikamAuthor -CustomerId $Data.ContosoId | Should -BeNullOrEmpty
            Get-SqlWizardCustomerRole -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }

    It 'Filters by customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $roles = @(Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId)

            $roles.RoleName | Should -Be @('Contoso-Author', 'Contoso-Reader')
            ($roles | Where-Object -FilterScript { $_.RoleName -eq 'Contoso-Reader' }).IdentityGroup | Should -Be 'LAB\Contoso-Readers'
        }
    }
}
