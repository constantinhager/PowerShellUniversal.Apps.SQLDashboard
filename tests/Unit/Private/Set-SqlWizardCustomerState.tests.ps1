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
Describe 'Set-SqlWizardCustomerState' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db")
        $null = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Kept'
    }

    It 'Takes all access to a deactivated customer away and keeps its data' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $customer = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.ContosoId -State Deactivated -Confirm:$false

            $customer.Status | Should -Be 'Deactivated'
            $customer.DeactivatedBy | Should -Be 'admin'
            Get-SqlWizardCustomer -Context $Data.ContosoAuthor | Should -BeNullOrEmpty
            Get-SqlWizardDefinition -Context $Data.ContosoReader | Should -BeNullOrEmpty
            (Get-SqlWizardCustomer -Context $Data.Admin).Name | Should -Be @('Fabrikam')
            (Get-SqlWizardDefinition -Context $Data.Admin -CustomerId $Data.ContosoId) | Should -BeNullOrEmpty
            (Get-SqlWizardCustomer -Context $Data.Admin -IncludeDeactivated).Name | Should -Be @('Contoso', 'Fabrikam')
        }
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InstallDefinition | Should -Be 1
    }

    It 'Ignores -IncludeDeactivated for a user without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.ContosoId -State Deactivated -Confirm:$false

            Get-SqlWizardCustomer -Context $Data.ContosoAuthor -IncludeDeactivated | Should -BeNullOrEmpty
        }
    }

    It 'Gives the access back when the customer is reactivated' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.ContosoId -State Deactivated -Confirm:$false

            $customer = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.ContosoId -State Active -Confirm:$false

            $customer.Status | Should -Be 'Active'
            $customer.DeactivatedAt | Should -BeNullOrEmpty
            (Get-SqlWizardDefinition -Context $Data.ContosoReader).Name | Should -Be 'SQL-Kept'
        }
    }

    It 'Refuses <Name>' -ForEach @(
        @{ Name = 'a user without the Administrator role'; Caller = 'ContosoAuthor'; State = 'Deactivated'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'the state the customer has already'; Caller = 'Admin'; State = 'Active'; Exception = [System.InvalidOperationException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Caller = $Caller; State = $State; Exception = $Exception } -ScriptBlock {
            param ($Data, $Caller, $State, $Exception)
            { Set-SqlWizardCustomerState -Context $Data.$Caller -Id $Data.ContosoId -State $State -Confirm:$false } | Should -Throw -ExceptionType $Exception
            (Get-SqlWizardCustomer -Context $Data.Admin -Id $Data.ContosoId).Status | Should -Be 'Active'
        }
    }
}
