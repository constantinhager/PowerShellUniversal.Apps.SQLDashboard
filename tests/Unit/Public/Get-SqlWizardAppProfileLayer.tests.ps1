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
Describe 'Get-SqlWizardAppProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test, with Contoso's Admin role, the layer Environment with Prod, and the layer Site with Frankfurt.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "profile-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 4 } -Confirm:$false
            $frankfurt = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Confirm:$false
            @{ Environment = $environment.Id; Site = $site.Id; Prod = $prod.Id; Frankfurt = $frankfurt.Id }
        }
    }

    It 'Says whether <User> may change the layers and profiles' -ForEach @(
        @{ User = 'admin'; Roles = @('Administrator'); CanEdit = $true }
        @{ User = 'erin'; Roles = @('SqlWizard-User', 'Contoso-Admin'); CanEdit = $true }
        @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); CanEdit = $false }
        @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); CanEdit = $false }
    ) {
        $layers = @(Get-SqlWizardAppProfileLayer)

        $layers.Name | Should -Be @('Environment', 'Site')
        $layers[0].CanEdit | Should -Be $CanEdit
        $layers[0].Profiles.Name | Should -Be @('Prod')
        $layers[1].Profiles.Name | Should -Be @('Frankfurt')
    }

    It 'Sums up the settings of each profile in one line for the page' {
        $User = 'admin'
        $Roles = @('Administrator')

        $layers = @(Get-SqlWizardAppProfileLayer)

        $layers[0].Profiles[0].SettingCount | Should -Be 1
        $layers[0].Profiles[0].SettingSummary | Should -Be 'Max degree of parallelism: 4'
        $layers[1].Profiles[0].SettingCount | Should -Be 0
        $layers[1].Profiles[0].SettingSummary | Should -BeNullOrEmpty
    }

    It 'Returns only the layers of the named customer' {
        $User = 'admin'
        $Roles = @('Administrator')

        Get-SqlWizardAppProfileLayer -CustomerId $script:data.FabrikamId | Should -BeNullOrEmpty
        @(Get-SqlWizardAppProfileLayer -CustomerId $script:data.ContosoId).Name | Should -Be @('Environment', 'Site')
    }

    It 'Returns nothing to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        Get-SqlWizardAppProfileLayer | Should -BeNullOrEmpty
    }
}
