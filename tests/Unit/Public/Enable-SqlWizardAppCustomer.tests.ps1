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
Describe 'Enable-SqlWizardAppCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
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
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.ContosoId -State Deactivated -Confirm:$false
        }

        # PSU role store of the test: names of the roles that exist. The test groups LAB\... resolve to fixed SIDs.
        $script:psuRoles = [System.Collections.Generic.List[string]]::new([string[]]@('Fabrikam-Author'))
        Mock -ModuleName $script:moduleName -CommandName Get-PSURole -MockWith {
            if ($Name -in $script:psuRoles) { [pscustomobject]@{ Id = [array]::IndexOf($script:psuRoles.ToArray(), $Name) + 100; Name = $Name } }
        }
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -MockWith { $script:psuRoles.Add($Name) }
        Mock -ModuleName $script:moduleName -CommandName Remove-PSURole -MockWith { $script:psuRoles.RemoveAt($Id - 100) }
        Mock -ModuleName $script:moduleName -CommandName Resolve-SqlWizardGroupClaim -MockWith {
            [pscustomobject]@{ ClaimType = 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid'; ClaimValue = "SID-of-$IdentityGroup" }
        }
    }

    It 'Recreates the PSU roles for the recorded groups and gives the members their access back' {
        $User = 'admin'
        $Roles = @('Administrator')

        $customer = Enable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false

        $customer.Status | Should -Be 'Active'
        $script:psuRoles | Should -Be @('Fabrikam-Author', 'Contoso-Author', 'Contoso-Reader')
        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 1 -Exactly -ParameterFilter { $Name -eq 'Contoso-Reader' -and $ClaimValue -eq 'SID-of-LAB\Contoso-Readers' }

        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')
        @(Get-SqlWizardAppCustomer).Name | Should -Be @('Contoso')
    }

    It 'Refuses <Name> and leaves the customer deactivated' -ForEach @(
        @{ Name = 'a user without the Administrator role'; User = 'carol'; Roles = @('SqlWizard-User', 'Fabrikam-Author'); Existing = @(); Message = 'Only a PSU Administrator*' }
        @{ Name = 'a customer whose PSU role exists already'; User = 'admin'; Roles = @('Administrator'); Existing = @('Contoso-Reader'); Message = '*Contoso-Reader exists already*' }
    ) {
        foreach ($roleName in $Existing) {
            $script:psuRoles.Add($roleName)
        }

        { Enable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false } | Should -Throw $Message

        Should -Invoke -ModuleName $script:moduleName -CommandName New-PSURole -Times 0 -Exactly
        $User = 'admin'
        $Roles = @('Administrator')
        (Get-SqlWizardAppCustomer -IncludeDeactivated | Where-Object -FilterScript { $_.Name -eq 'Contoso' }).Status | Should -Be 'Deactivated'
    }

    It 'Removes the created PSU role when the second one fails' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -ParameterFilter { $Name -eq 'Contoso-Reader' } -MockWith { throw 'PSU refused the role.' }

        { Enable-SqlWizardAppCustomer -Id $script:data.ContosoId -Confirm:$false } | Should -Throw '*PSU refused the role*'

        $script:psuRoles | Should -Be @('Fabrikam-Author')
        (Get-SqlWizardAppCustomer -IncludeDeactivated | Where-Object -FilterScript { $_.Name -eq 'Contoso' }).Status | Should -Be 'Deactivated'
    }

    It 'Refuses an active customer' {
        $User = 'admin'
        $Roles = @('Administrator')

        { Enable-SqlWizardAppCustomer -Id $script:data.FabrikamId -Confirm:$false } | Should -Throw '*active already*'
    }
}
