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
Describe 'Remove-SqlWizardAppOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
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

    It 'Refuses an Author, and lets the customer''s Admin role remove a team' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        { Remove-SqlWizardAppOwnerTeam -Id $script:teamId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])

        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        Remove-SqlWizardAppOwnerTeam -Id $script:teamId -Confirm:$false
        Get-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId | Where-Object -Property Added | Select-Object -ExpandProperty Name | Should -Be @('SQL')
    }
}
