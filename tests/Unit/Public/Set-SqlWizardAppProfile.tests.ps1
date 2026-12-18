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
Describe 'Set-SqlWizardAppProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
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
    It 'Renames a profile and changes only what the call names' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $environmentProfile = Set-SqlWizardAppProfile -Kind Environment -Id $script:ids.Prod -Name ' Production ' -Confirm:$false
        $site = Set-SqlWizardAppProfile -Kind Site -Id $script:ids.Frankfurt -Name 'FRA' -Confirm:$false

        $environmentProfile.Name | Should -Be 'Production'
        $environmentProfile.MediaMode | Should -Be 'Copy'
        $environmentProfile.Settings['maxDop'] | Should -Be 4
        $site.Name | Should -Be 'FRA'
    }

    It 'Changes the media mode of an environment profile' {
        $User = 'admin'
        $Roles = @('Administrator')

        (Set-SqlWizardAppProfile -Kind Environment -Id $script:ids.Prod -MediaMode CredSsp -Confirm:$false).MediaMode | Should -Be 'CredSsp'
    }

    It 'Refuses a Reader of the customer' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { Set-SqlWizardAppProfile -Kind Environment -Id $script:ids.Prod -Name 'Renamed' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}