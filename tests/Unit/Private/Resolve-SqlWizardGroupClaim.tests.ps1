BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# Group names are translated with Windows account lookup.
Describe 'Resolve-SqlWizardGroupClaim' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Translates <Group> to the group SID claim' -ForEach @(
        @{ Group = 'BUILTIN\Users'; Sid = 'S-1-5-32-545' }
        @{ Group = ' BUILTIN\Administrators '; Sid = 'S-1-5-32-544' }
        @{ Group = 'S-1-5-21-1-2-3-1105'; Sid = 'S-1-5-21-1-2-3-1105' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Group = $Group; Sid = $Sid } -ScriptBlock {
            param ($Group, $Sid)
            $claim = Resolve-SqlWizardGroupClaim -IdentityGroup $Group

            $claim.ClaimType | Should -Be 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid'
            $claim.ClaimValue | Should -Be $Sid
        }
    }

    It 'Refuses a group that does not exist' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            { Resolve-SqlWizardGroupClaim -IdentityGroup 'NOSUCHDOMAIN\NoSuchGroup-7f3a' } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Keeps the value as entered for another claim type' {
        $original = Get-PSFConfigValue -FullName 'SqlInstallWizard.Role.ClaimType'
        Set-PSFConfig -FullName 'SqlInstallWizard.Role.ClaimType' -Value 'groups'
        try {
            InModuleScope -ModuleName $script:moduleName -ScriptBlock {
                $claim = Resolve-SqlWizardGroupClaim -IdentityGroup '3f1c9e2a-0000-4000-8000-000000000001'

                $claim.ClaimType | Should -Be 'groups'
                $claim.ClaimValue | Should -Be '3f1c9e2a-0000-4000-8000-000000000001'
            }
        }
        finally {
            Set-PSFConfig -FullName 'SqlInstallWizard.Role.ClaimType' -Value $original
        }
    }
}
