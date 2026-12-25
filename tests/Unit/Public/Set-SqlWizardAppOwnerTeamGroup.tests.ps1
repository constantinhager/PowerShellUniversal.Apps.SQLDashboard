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
Describe 'Set-SqlWizardAppOwnerTeamGroup' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test with Contoso's Admin role and the owner team AD.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "appteamgroup-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:teamId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false).Id
        }

        # PSU role store of the test.
        $script:psuRoles = [System.Collections.Generic.Dictionary[string, object]]::new()
        $script:nextRoleId = 100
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
        $script:usersSid = [System.Security.Principal.NTAccount]::new('BUILTIN\Users').Translate([System.Security.Principal.SecurityIdentifier]).Value
        $script:adminsSid = [System.Security.Principal.NTAccount]::new('BUILTIN\Administrators').Translate([System.Security.Principal.SecurityIdentifier]).Value
    }

    It 'Lets the customer''s Admin create, replace, and remove the team''s PSU role' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $team = Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'BUILTIN\Users' -Confirm:$false
        $team.RoleName | Should -BeExactly 'Contoso-OwnerTeam-AD'
        $script:psuRoles['Contoso-OwnerTeam-AD'].ClaimValue | Should -Be $script:usersSid
        $script:psuRoles['Contoso-OwnerTeam-AD'].Description | Should -BeLike '*owner team AD of customer Contoso*'

        $null = Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'BUILTIN\Administrators' -Confirm:$false
        $script:psuRoles['Contoso-OwnerTeam-AD'].ClaimValue | Should -Be $script:adminsSid

        (Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup '' -Confirm:$false).RoleName | Should -BeNullOrEmpty
        $script:psuRoles.ContainsKey('Contoso-OwnerTeam-AD') | Should -BeFalse
    }

    It 'Refuses a group that does not resolve and changes nothing' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        { Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'NOSUCHDOMAIN\NoSuchGroup' -Confirm:$false } | Should -Throw -ExpectedMessage '*was not found*'
        $script:psuRoles.Count | Should -Be 0
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CustomerRole | Should -Be 4
    }

    It 'Puts the record back when PSU refuses the role' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        Mock -ModuleName $script:moduleName -CommandName New-PSURole -MockWith { throw 'PSU refused the role.' }

        { Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw -ExpectedMessage '*PSU refused*'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CustomerRole | Should -Be 4
    }

    It 'Refuses a PSU role name that exists already' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $script:psuRoles['Contoso-OwnerTeam-AD'] = [pscustomobject]@{ Id = 1; Name = 'Contoso-OwnerTeam-AD' }

        { Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'BUILTIN\Users' -Confirm:$false } | Should -Throw -ExpectedMessage '*exists already*'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CustomerRole | Should -Be 4
    }

    It 'Moves the PSU role when the team is renamed and removes it with the team' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $null = Set-SqlWizardAppOwnerTeamGroup -Id $script:teamId -IdentityGroup 'BUILTIN\Users' -Confirm:$false

        (Rename-SqlWizardAppOwnerTeam -Id $script:teamId -Name 'Directory' -Confirm:$false).RoleName | Should -BeExactly 'Contoso-OwnerTeam-Directory'
        @($script:psuRoles.Keys) | Should -Be @('Contoso-OwnerTeam-Directory')
        $script:psuRoles['Contoso-OwnerTeam-Directory'].ClaimValue | Should -Be $script:usersSid

        Remove-SqlWizardAppOwnerTeam -Id $script:teamId -Confirm:$false
        $script:psuRoles.Count | Should -Be 0
    }
}
