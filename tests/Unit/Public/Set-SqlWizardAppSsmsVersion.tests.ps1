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
Describe 'Set-SqlWizardAppSsmsVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-ssms-set.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }
    It 'Sets a typed version for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')

        (Set-SqlWizardAppSsmsVersion -Version '22.12.1' -Confirm:$false).Version | Should -Be '22.12.1'
        (Get-SqlWizardAppSsmsVersion).RequiredVersion | Should -Be '22.12.1'
    }

    It 'Takes the current version of the release channel with -UseLatest' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -MockWith { [pscustomobject]@{ Version = '22.13.2'; BuildVersion = '22.13.12514.329'; Error = $null } }

        (Set-SqlWizardAppSsmsVersion -UseLatest -Confirm:$false).Version | Should -Be '22.13.2'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -Times 1 -Exactly -ParameterFilter { $Force }
    }

    It 'Asks for a typed version when Microsoft gives no answer' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -MockWith { [pscustomobject]@{ Version = $null; BuildVersion = $null; Error = 'No answer.' } }

        { Set-SqlWizardAppSsmsVersion -UseLatest -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*Type the version instead*'
    }

    It 'Refuses an author' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Set-SqlWizardAppSsmsVersion -Version '22.13.2' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
