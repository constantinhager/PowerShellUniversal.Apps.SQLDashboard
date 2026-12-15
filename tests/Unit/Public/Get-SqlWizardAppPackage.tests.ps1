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
Describe 'Get-SqlWizardAppPackage' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalOutput = Get-PSFConfigValue -FullName 'SqlInstallWizard.Package.OutputPath'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-packages.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Packages'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value (Join-Path -Path $TestDrive -ChildPath 'packages')

        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $script:package = New-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -Confirm:$false
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value $script:originalOutput
    }

    It 'Lists the package with its version and content to a reader' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $packages = @(Get-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -IncludeContent)

        $packages.Count | Should -Be 1
        $packages[0].Id | Should -Be $script:package.Id
        $packages[0].Version | Should -Be 1
        $packages[0].Exists | Should -BeTrue
        @($packages[0].Files | Where-Object -FilterScript { $_ -like '*manifest.json' }).Count | Should -Be 1
    }

    It 'Reports the definition as not found to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        { Get-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }
}
