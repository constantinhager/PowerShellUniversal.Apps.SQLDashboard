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
    $script:groupSid = 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid'
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build; group names are translated with Windows account lookup.
Describe 'Set-SqlWizardAppCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test: Contoso's roles are mapped to LAB\Contoso-Readers and LAB\Contoso-Authors.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "setcustomer-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath

        # PSU role store of the test, with Contoso's two roles as PSU holds them.
        $script:psuRoles = [System.Collections.Generic.Dictionary[string, object]]::new()
        $script:nextRoleId = 100
        foreach ($roleName in 'Contoso-Reader', 'Contoso-Author') {
            $script:psuRoles[$roleName] = [pscustomobject]@{ Id = $script:nextRoleId++; Name = $roleName; Description = "Old description of $roleName"; ClaimType = $script:groupSid; ClaimValue = "S-1-5-21-1-1-1-$script:nextRoleId" }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-PSURole -MockWith {
            if ($script:psuRoles.ContainsKey($Name)) { $script:psuRoles[$Name] }
        }
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -MockWith {
            $script:psuRoles[$Name] = [pscustomobject]@{ Id = $script:nextRoleId++; Name = $Name; Description = $Description; ClaimType = $ClaimType; ClaimValue = $ClaimValue }
        }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -MockWith {
            $roleName = @($script:psuRoles.Values | Where-Object -Property Id -EQ $Id)[0].Name
            $null = $script:psuRoles.Remove($roleName)
        }
    }

    It 'Maps both PSU roles of an active customer to the new groups and records them' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup 'BUILTIN\Users' -AuthorGroup ' BUILTIN\Administrators ' -Confirm:$false

        ($customer.Roles | Where-Object -Property Permission -EQ 'Read').IdentityGroup | Should -Be 'BUILTIN\Users'
        ($customer.Roles | Where-Object -Property Permission -EQ 'Author').IdentityGroup | Should -Be 'BUILTIN\Administrators'
        $script:psuRoles['Contoso-Reader'].ClaimValue | Should -Be 'S-1-5-32-545'
        $script:psuRoles['Contoso-Author'].ClaimValue | Should -Be 'S-1-5-32-544'
        $script:psuRoles['Contoso-Reader'].Description | Should -Be 'Old description of Contoso-Reader'
    }

    It 'Changes only the role whose group is new' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'LAB\Contoso-Authors' -Confirm:$false

        ($customer.Roles | Where-Object -Property Permission -EQ 'Author').IdentityGroup | Should -Be 'LAB\Contoso-Authors'
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly -ParameterFilter { $Name -eq 'Contoso-Reader' }
    }

    It 'Gives a member of the role access with the same role name as before' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup 'BUILTIN\Users' -Confirm:$false

        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')
        (@(Get-SqlWizardAppCustomer)).Name | Should -Be @('Contoso')
    }

    It 'Records the new group of a deactivated customer without touching PSU' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Disable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup 'BUILTIN\Users' -Confirm:$false

        $customer.Status | Should -Be 'Deactivated'
        ($customer.Roles | Where-Object -Property Permission -EQ 'Read').IdentityGroup | Should -Be 'BUILTIN\Users'
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
    }

    It 'Refuses <Name> and changes nothing' -ForEach @(
        @{ Name = 'a user without the Administrator role'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Reader = 'BUILTIN\Users'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'an unknown group'; User = 'admin'; Roles = @('Administrator'); Reader = 'NOSUCHDOMAIN\NoSuchGroup-7f3a'; Exception = [System.ArgumentException] }
        @{ Name = 'an empty group'; User = 'admin'; Roles = @('Administrator'); Reader = ' '; Exception = [System.ArgumentException] }
    ) {
        { Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup $Reader -Confirm:$false } | Should -Throw -ExceptionType $Exception

        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 0 -Exactly
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
    }

    It 'Refuses a call without a group' {
        $User = 'admin'
        $Roles = @('Administrator')

        { Set-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException])
    }

    It 'Reports an unknown customer as not found' {
        $User = 'admin'
        $Roles = @('Administrator')

        { Set-SqlWizardAppCustomer -Id ([guid]::NewGuid().ToString()) -ReaderGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }

    It 'Restores both PSU roles and the records when the second role fails' {
        $User = 'admin'
        $Roles = @('Administrator')
        $before = @{ Reader = $script:psuRoles['Contoso-Reader'].ClaimValue; Author = $script:psuRoles['Contoso-Author'].ClaimValue }
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -ParameterFilter { $Name -eq 'Contoso-Author' -and $ClaimValue -eq 'S-1-5-32-544' } -MockWith { throw 'PSU refused the role.' }

        { Set-SqlWizardAppCustomer -Id $script:data.ContosoId -ReaderGroup 'BUILTIN\Users' -AuthorGroup 'BUILTIN\Administrators' -Confirm:$false } | Should -Throw '*PSU refused the role*'

        $script:psuRoles['Contoso-Reader'].ClaimValue | Should -Be $before.Reader
        $script:psuRoles['Contoso-Author'].ClaimValue | Should -Be $before.Author
        $customer = Get-SqlWizardAppCustomer -IncludeDeactivated | Where-Object -Property Name -EQ 'Contoso'
        @($customer.Roles.IdentityGroup | Sort-Object) | Should -Be @('LAB\Contoso-Authors', 'LAB\Contoso-Readers')
    }

    It 'Adds the Admin role when the customer has none' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -AdminGroup 'BUILTIN\Administrators' -Confirm:$false

        ($customer.Roles | Where-Object -Property Permission -EQ 'Admin').IdentityGroup | Should -Be 'BUILTIN\Administrators'
        $script:psuRoles['Contoso-Admin'].ClaimValue | Should -Be 'S-1-5-32-544'
        $script:psuRoles['Contoso-Admin'].Description | Should -BeLike '*change the profiles of*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 0 -Exactly
    }

    It 'Maps an existing Admin role to a new group' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -AdminGroup 'BUILTIN\Administrators' -Confirm:$false

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -AdminGroup 'BUILTIN\Users' -Confirm:$false

        @($customer.Roles | Where-Object -Property Permission -EQ 'Admin').Count | Should -Be 1
        $script:psuRoles['Contoso-Admin'].ClaimValue | Should -Be 'S-1-5-32-545'
    }

    It 'Refuses an Admin group for a deactivated customer' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Disable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false

        { Set-SqlWizardAppCustomer -Id $script:data.ContosoId -AdminGroup 'BUILTIN\Administrators' -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException])

        $script:psuRoles.ContainsKey('Contoso-Admin') | Should -BeFalse
    }

    It 'Adds the StepMaintainer role when the customer has none' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Set-SqlWizardAppCustomer -Id $script:data.ContosoId -StepMaintainerGroup 'BUILTIN\Users' -Confirm:$false

        ($customer.Roles | Where-Object -Property Permission -EQ 'StepMaintainer').RoleName | Should -Be 'Contoso-StepMaintainer'
        $script:psuRoles['Contoso-StepMaintainer'].ClaimValue | Should -Be 'S-1-5-32-545'
        $script:psuRoles['Contoso-StepMaintainer'].Description | Should -BeLike '*enable and retire custom install steps for*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 0 -Exactly
    }
}
