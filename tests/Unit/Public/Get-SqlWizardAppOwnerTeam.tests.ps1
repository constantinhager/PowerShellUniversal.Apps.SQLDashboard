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
Describe 'Get-SqlWizardAppOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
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
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "team-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:teamId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false).Id
        }
    }

    It 'Lists SQL first, then the added teams, then the teams a step names that are not added' {
        $teamIds = Initialize-SqlWizardTestTeamStep -Data $script:data -Root (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid()))
        $null = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Rename-SqlWizardOwnerTeam -Context $Data.Admin -Id (Get-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId).Id -Name 'Network' -Confirm:$false
        }
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $rows = @(Get-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId)

        $rows.Name | Should -Be @('SQL', 'Network', 'AD')
        $rows[0].Fixed | Should -BeTrue
        $rows[0].BuiltInSteps | Should -Contain 'Instance'
        $rows[1].Added | Should -BeTrue
        $rows[2].Added | Should -BeFalse
        $rows[2].CustomSteps | Should -Be @('AdThing', 'Verifier')
        $teamIds.Count | Should -Be 2
    }

    It 'Returns nothing for a customer the caller has no role for' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        Get-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId | Should -BeNullOrEmpty
    }
}
