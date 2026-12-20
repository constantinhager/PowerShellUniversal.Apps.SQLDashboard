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
Describe 'Remove-SqlWizardAppProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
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

    It 'Removes an empty layer and refuses one with profiles' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $empty = New-SqlWizardAppProfileLayer -CustomerId $script:data.ContosoId -Name 'Typo' -Confirm:$false

        Remove-SqlWizardAppProfileLayer -Id $empty.Id -Confirm:$false

        @(Get-SqlWizardAppProfileLayer).Name | Should -Be @('Environment', 'Site')
        { Remove-SqlWizardAppProfileLayer -Id $script:ids.Site -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException])
    }

    It 'Refuses an Author of the customer' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Remove-SqlWizardAppProfileLayer -Id $script:ids.Site -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
