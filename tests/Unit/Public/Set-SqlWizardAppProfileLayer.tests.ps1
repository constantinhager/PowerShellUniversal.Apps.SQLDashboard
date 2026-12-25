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
Describe 'Set-SqlWizardAppProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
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

    It 'Renames a layer and moves it in the merge order' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $changed = Set-SqlWizardAppProfileLayer -Id $script:ids.Site -Name ' Location ' -Move Up -Confirm:$false

        $changed.Name | Should -Be 'Location'
        $changed.Position | Should -Be 1
        @(Get-SqlWizardAppProfileLayer).Name | Should -Be @('Location', 'Environment')
    }

    It 'Refuses a Reader of the customer' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { Set-SqlWizardAppProfileLayer -Id $script:ids.Site -Move Up -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
