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
Describe 'Get-SqlWizardAppSsmsVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-ssms-get.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }
    It 'Returns NotSet before an administrator sets a version, also to an author' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -MockWith { [pscustomobject]@{ Version = '22.13.2'; BuildVersion = '22.13.12514.329'; Error = $null } }

        $ssms = Get-SqlWizardAppSsmsVersion -CheckMicrosoft

        $ssms.RequiredVersion | Should -BeNullOrEmpty
        $ssms.LatestVersion | Should -Be '22.13.2'
        $ssms.Status | Should -Be 'NotSet'
    }

    It 'Compares the required version with Microsoft''s: <Latest> gives <Status>' -ForEach @(
        @{ Latest = '22.13.2'; Problem = $null; Status = 'Current' }
        @{ Latest = '22.14'; Problem = $null; Status = 'Newer' }
        @{ Latest = $null; Problem = 'The PSU host could not read the SSMS release channel.'; Status = 'NotChecked' }
    ) {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Set-SqlWizardAppSsmsVersion -Version '22.13.2' -Confirm:$false
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -MockWith { [pscustomobject]@{ Version = $Latest; BuildVersion = $null; Error = $Problem } }

        $ssms = Get-SqlWizardAppSsmsVersion -CheckMicrosoft

        $ssms.RequiredVersion | Should -Be '22.13.2'
        $ssms.ChangedBy | Should -Be 'admin'
        $ssms.Status | Should -Be $Status
    }

    It 'Asks Microsoft only with -CheckMicrosoft' {
        $User = 'admin'
        $Roles = @('Administrator')
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSsmsLatest -MockWith { throw 'Microsoft must not be asked.' }

        (Get-SqlWizardAppSsmsVersion).Status | Should -BeNullOrEmpty
    }
}
