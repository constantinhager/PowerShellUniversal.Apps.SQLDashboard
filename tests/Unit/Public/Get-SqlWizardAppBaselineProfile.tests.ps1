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
Describe 'Get-SqlWizardAppBaselineProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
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
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 4 } -Confirm:$false
            $frankfurt = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Confirm:$false
            @{ Prod = $prod.Id; Frankfurt = $frankfurt.Id; Environment = $environment.Id; Site = $site.Id }
        }
    }
    It 'Returns the baseline settings to any signed-in user' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Set-SqlWizardAppProfileSetting -Kind Baseline -Name 'tcpPort' -Value '1500' -Confirm:$false

        $User = 'dave'
        $Roles = @('SqlWizard-User')
        $baseline = Get-SqlWizardAppBaselineProfile

        $baseline.Settings['tcpPort'] | Should -Be 1500
        $baseline.UpdatedBy | Should -Be 'admin'
    }
}