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
Describe 'New-SqlWizardAppProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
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
    It 'Lets the customer''s Admin role add an environment and a site profile' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $environmentProfile = New-SqlWizardAppProfile -CustomerId $script:data.ContosoId -Name ' Dev ' -MediaMode CredSsp -Confirm:$false
        $site = New-SqlWizardAppProfile -EnvironmentProfileId $environmentProfile.Id -Name 'Berlin' -Confirm:$false

        $environmentProfile.Name | Should -Be 'Dev'
        $environmentProfile.MediaMode | Should -Be 'CredSsp'
        $site.Name | Should -Be 'Berlin'
        (@(Get-SqlWizardAppProfile) | Where-Object -Property Name -EQ 'Dev').Sites.Name | Should -Be @('Berlin')
    }

    It 'Refuses an Author of the customer' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { New-SqlWizardAppProfile -CustomerId $script:data.ContosoId -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}