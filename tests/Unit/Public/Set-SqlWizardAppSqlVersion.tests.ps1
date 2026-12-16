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
Describe 'Set-SqlWizardAppSqlVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-setversion.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $script:versionsBefore = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SqlVersion
    }

    It 'Adds a version with the default name for an administrator' {
        $User = 'admin'
        $Roles = @('Administrator')

        $version = Set-SqlWizardAppSqlVersion -Version ' 2028 ' -ExtendedEnd '2039-01-11' -DbatoolsSupported $true -Confirm:$false

        $version.Version | Should -Be '2028'
        $version.Name | Should -Be 'SQL Server 2028'
        @(Get-SqlWizardAppSqlVersion -IncludeUnavailable).Version | Should -Contain '2028'
    }

    It 'Lists versions that step 2 hides only with -IncludeUnavailable' {
        $User = 'admin'
        $Roles = @('Administrator')
        $null = Set-SqlWizardAppSqlVersion -Version '2014' -ExtendedEnd '2024-07-09' -DbatoolsSupported $true -Confirm:$false

        @(Get-SqlWizardAppSqlVersion).Version | Should -Not -Contain '2014'
        (Get-SqlWizardAppSqlVersion -IncludeUnavailable | Where-Object -Property Version -EQ '2014').IsAvailable | Should -BeFalse
    }

    It 'Refuses <Name> and changes nothing' -ForEach @(
        @{ Name = 'a user without the Administrator role'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Version = '2029'; End = '2040-01-01'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'a version that is not four digits'; User = 'admin'; Roles = @('Administrator'); Version = '2029 SP1'; End = '2040-01-01'; Exception = [System.ArgumentException] }
        @{ Name = 'a date in another format'; User = 'admin'; Roles = @('Administrator'); Version = '2029'; End = '01.01.2040'; Exception = [System.ArgumentException] }
    ) {
        { Set-SqlWizardAppSqlVersion -Version $Version -ExtendedEnd $End -DbatoolsSupported $true -Confirm:$false } | Should -Throw -ExceptionType $Exception

        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table SqlVersion | Should -Be $script:versionsBefore
    }
}
