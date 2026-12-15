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

# The bundled native SQLite library is the Windows x64 build.
Describe 'Disable-SqlWizardAppCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath

        # PSU role store of the test: names of the roles that exist.
        $script:psuRoles = [System.Collections.Generic.List[string]]::new([string[]]@('Contoso-Author', 'Contoso-Reader', 'Fabrikam-Author'))
        Mock -ModuleName $script:moduleName -CommandName Get-PSURole -MockWith {
            if ($Name -in $script:psuRoles) { [pscustomobject]@{ Id = [array]::IndexOf($script:psuRoles.ToArray(), $Name) + 100; Name = $Name } }
        }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -MockWith { $script:psuRoles.RemoveAt($Id - 100) }
    }

    It 'Deactivates the customer, removes its PSU roles, and takes its members access away' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Disable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false

        $customer.Status | Should -Be 'Deactivated'
        $script:psuRoles | Should -Be @('Fabrikam-Author')

        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Get-SqlWizardAppCustomer | Should -BeNullOrEmpty
    }

    It 'Refuses a user without the Administrator role and removes nothing' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Disable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-PSURole -Times 0 -Exactly
        @(Get-SqlWizardAppCustomer).Name | Should -Be @('Contoso')
    }

    It 'Keeps the customer deactivated and names the PSU role it could not remove' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -ParameterFilter { $Id -eq 100 } -MockWith { throw 'PSU refused.' }

        { Disable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false } | Should -Throw '*could not be removed: Contoso-Author*'

        (Get-SqlWizardAppCustomer -IncludeDeactivated | Where-Object -FilterScript { $_.Name -eq 'Contoso' }).Status | Should -Be 'Deactivated'
    }
}
