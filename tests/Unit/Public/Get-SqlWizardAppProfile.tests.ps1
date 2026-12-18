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
Describe 'Get-SqlWizardAppProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test, with Contoso's Admin role and its environment profile Prod with the site Frankfurt.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "profile-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $environmentProfile = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ maxDop = 4 } -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $environmentProfile.Id -Name 'Frankfurt' -Confirm:$false
            @{ Prod = $environmentProfile.Id; Frankfurt = $site.Id }
        }
    }
    It 'Says whether <User> may change the profiles' -ForEach @(
        @{ User = 'admin'; Roles = @('Administrator'); CanEdit = $true }
        @{ User = 'erin'; Roles = @('SqlWizard-User', 'Contoso-Admin'); CanEdit = $true }
        @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); CanEdit = $false }
        @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); CanEdit = $false }
    ) {
        $environmentProfile = @(Get-SqlWizardAppProfile)

        $environmentProfile.Name | Should -Be @('Prod')
        $environmentProfile[0].CanEdit | Should -Be $CanEdit
        $environmentProfile[0].Sites.Name | Should -Be @('Frankfurt')
    }

    It 'Sums up the settings of each profile in one line for the overview' {
        $User = 'admin'
        $Roles = @('Administrator')

        $environmentProfile = @(Get-SqlWizardAppProfile)[0]

        $environmentProfile.SettingCount | Should -Be 1
        $environmentProfile.SettingSummary | Should -Be 'Max degree of parallelism: 4'
        $environmentProfile.Sites[0].SettingCount | Should -Be 0
        $environmentProfile.Sites[0].SettingSummary | Should -BeNullOrEmpty
    }

    It 'Returns only the profiles of the named customer' {
        $User = 'admin'
        $Roles = @('Administrator')

        Get-SqlWizardAppProfile -CustomerId $script:data.FabrikamId | Should -BeNullOrEmpty
        @(Get-SqlWizardAppProfile -CustomerId $script:data.ContosoId).Name | Should -Be @('Prod')
    }

    It 'Returns nothing to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        Get-SqlWizardAppProfile | Should -BeNullOrEmpty
    }
}