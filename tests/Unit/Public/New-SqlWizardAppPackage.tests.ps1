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
Describe 'New-SqlWizardAppPackage' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:originalOutput = Get-PSFConfigValue -FullName 'SqlInstallWizard.Package.OutputPath'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-package.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Package'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value (Join-Path -Path $TestDrive -ChildPath 'packages')
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
        Set-PSFConfig -FullName 'SqlInstallWizard.Package.OutputPath' -Value $script:originalOutput
    }

    It 'Generates the package of the latest version' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $package = New-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -Confirm:$false

        $package.DefinitionVersionId | Should -Be $script:version.Id
        $package.FilePath | Should -Exist
    }

    It 'Refuses a version that does not exist' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { New-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -Version 7 -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }

    It 'Refuses a reader' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        { New-SqlWizardAppPackage -DefinitionId $script:version.DefinitionId -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
