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
Describe 'Add-SqlWizardCustomerRole' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'role.db')
    }

    It 'Records a role that then grants its permission' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $role = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.FabrikamId -RoleName 'Fabrikam-Reader' -Permission Read -IdentityGroup 'LAB\Fabrikam-Readers'
            $member = New-SqlWizardDataContext -UserName 'frank' -Role 'Fabrikam-Reader' -DatabasePath $Data.DatabasePath

            $role.Permission | Should -Be 'Read'
            (Get-SqlWizardCustomer -Context $member).Name | Should -Be 'Fabrikam'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardCustomerRole -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -RoleName 'Contoso-Extra' -Permission Author -IdentityGroup 'LAB\x' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Reports an unknown customer as not found' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId ([guid]::NewGuid().ToString()) -RoleName 'Ghost-Reader' -Permission Read -IdentityGroup 'LAB\x' } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses a role name that another customer already uses' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.FabrikamId -RoleName 'Contoso-Author' -Permission Author -IdentityGroup 'LAB\x' } | Should -Throw '*UNIQUE constraint failed*'
        }
    }
}
