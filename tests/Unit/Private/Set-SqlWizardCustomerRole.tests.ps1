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
Describe 'Set-SqlWizardCustomerRole' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'setrole.db')
    }

    It 'Records the new group and keeps the role name and permission' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $reader = Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Permission -EQ 'Read'

            $role = Set-SqlWizardCustomerRole -Context $Data.Admin -Id $reader.Id -IdentityGroup 'LAB\Contoso-SQL-Readers' -Confirm:$false

            $role.IdentityGroup | Should -Be 'LAB\Contoso-SQL-Readers'
            $stored = Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Id -EQ $reader.Id
            $stored.IdentityGroup | Should -Be 'LAB\Contoso-SQL-Readers'
            $stored.RoleName | Should -Be 'Contoso-Reader'
            $stored.Permission | Should -Be 'Read'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $author = Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Permission -EQ 'Author'

            { Set-SqlWizardCustomerRole -Context $Data.ContosoAuthor -Id $author.Id -IdentityGroup 'LAB\x' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            (Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Id -EQ $author.Id).IdentityGroup | Should -Be 'LAB\Contoso-Authors'
        }
    }

    It 'Reports an unknown role as not found' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardCustomerRole -Context $Data.Admin -Id ([guid]::NewGuid().ToString()) -IdentityGroup 'LAB\x' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
