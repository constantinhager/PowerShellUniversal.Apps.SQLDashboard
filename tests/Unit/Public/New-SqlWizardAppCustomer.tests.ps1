BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # PowerShell Universal is not installed on build agents; stub its role commands so they can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'New-PSURole', 'Get-PSURole', 'Remove-PSURole') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding()]
                param ($Name, $Description, $ClaimType, $ClaimValue, $Id)
                throw 'Not mocked.'
            }
            $commandName
        }
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build; group names are translated with Windows account lookup.
Describe 'New-SqlWizardAppCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'appcustomer.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # PSU role store of the test: names of the roles that exist.
        $script:psuRoles = [System.Collections.Generic.List[string]]::new()
        Mock -ModuleName $script:moduleName -CommandName Get-PSURole -MockWith {
            if ($Name -in $script:psuRoles) { [pscustomobject]@{ Id = [array]::IndexOf($script:psuRoles.ToArray(), $Name) + 100; Name = $Name } }
        }
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -MockWith { $script:psuRoles.Add($Name) }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -MockWith { $script:psuRoles.RemoveAt($Id - 100) }
        $script:customersBefore = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer
    }

    It 'Creates both PSU roles with group SID claims and records the customer for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = New-SqlWizardAppCustomer -Name 'Northwind' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -Confirm:$false

        $customer.Name | Should -Be 'Northwind'
        $customer.Roles.RoleName | Should -Be @('Northwind-Author', 'Northwind-Reader')
        ($customer.Roles | Where-Object -FilterScript { $_.RoleName -eq 'Northwind-Reader' }).IdentityGroup | Should -Be 'BUILTIN\Users'
        $script:psuRoles | Should -Be @('Northwind-Reader', 'Northwind-Author')
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'Northwind-Reader' -and $ClaimType -eq 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid' -and $ClaimValue -eq 'S-1-5-32-545'
        }
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly -ParameterFilter { $Name -eq 'Northwind-Author' -and $ClaimValue -eq 'S-1-5-32-544' }
    }

    It 'Gives a member of the new Author role access to the new customer' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = New-SqlWizardAppCustomer -Name 'Tailspin' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -Confirm:$false

        $User = 'frank'
        $Roles = @('SqlWizard-User', 'Tailspin-Author')
        $visible = @(Get-SqlWizardAppCustomer)

        $visible.Name | Should -Be @('Tailspin')
        $visible[0].Permission | Should -Be 'Author'
    }

    It 'Refuses a user without the Administrator role and creates nothing' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { New-SqlWizardAppCustomer -Name 'Woodgrove' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer | Should -Be $script:customersBefore
    }

    It 'Refuses <Name> before creating any PSU role' -ForEach @(
        @{ Name = 'an invalid customer name'; Customer = 'Bad Name'; Reader = 'BUILTIN\Users'; Author = 'BUILTIN\Users'; Exception = [System.ArgumentException] }
        @{ Name = 'an unknown group'; Customer = 'Fourth'; Reader = 'NOSUCHDOMAIN\NoSuchGroup-7f3a'; Author = 'BUILTIN\Users'; Exception = [System.ArgumentException] }
        @{ Name = 'an empty group'; Customer = 'Fifth'; Reader = 'BUILTIN\Users'; Author = ' '; Exception = [System.ArgumentException] }
    ) {
        $User = 'admin'
        $Roles = @('Administrator')

        { New-SqlWizardAppCustomer -Name $Customer -ReaderGroup $Reader -AuthorGroup $Author -Confirm:$false } | Should -Throw -ExceptionType $Exception

        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
    }

    It 'Refuses a customer whose PSU role exists already' {
        $User = 'admin'
        $Roles = @('Administrator')
        $script:psuRoles.Add('Litware-Author')

        { New-SqlWizardAppCustomer -Name 'Litware' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw '*Litware-Author exists already*'

        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
    }

    It 'Removes the created PSU role when the second one fails' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -ParameterFilter { $Name -like '*-Author' } -MockWith { throw 'PSU refused the role.' }

        { New-SqlWizardAppCustomer -Name 'Proseware' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw '*PSU refused the role*'

        $script:psuRoles | Should -BeNullOrEmpty
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer | Should -Be $script:customersBefore
    }

    It 'Removes both PSU roles when the customer cannot be recorded' {
        $User = 'admin'
        $Roles = @('Administrator')

        # Contoso exists in the database, but its PSU roles do not exist in this test's role store.
        { New-SqlWizardAppCustomer -Name 'contoso' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw '*UNIQUE constraint failed*'

        $script:psuRoles | Should -BeNullOrEmpty
        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 2 -Exactly
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Customer | Should -Be $script:customersBefore
    }

    It 'Creates the Admin role too when an Admin group is given' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = New-SqlWizardAppCustomer -Name 'Adatum' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -AdminGroup 'BUILTIN\Administrators' -Confirm:$false

        $script:psuRoles | Should -Be @('Adatum-Reader', 'Adatum-Author', 'Adatum-Admin')
        ($customer.Roles | Where-Object -Property Permission -EQ 'Admin').RoleName | Should -Be 'Adatum-Admin'
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly -ParameterFilter { $Name -eq 'Adatum-Admin' -and $Description -like '*change the profiles of*' }
    }

    It 'Creates the StepMaintainer role too when a step maintainer group is given' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = New-SqlWizardAppCustomer -Name 'Wingtip' -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -StepMaintainerGroup 'BUILTIN\Users' -Confirm:$false

        $script:psuRoles | Should -Be @('Wingtip-Reader', 'Wingtip-Author', 'Wingtip-StepMaintainer')
        ($customer.Roles | Where-Object -Property Permission -EQ 'StepMaintainer').RoleName | Should -Be 'Wingtip-StepMaintainer'
    }
}
