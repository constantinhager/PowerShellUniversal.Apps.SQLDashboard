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
Describe 'Get-SqlWizardAppStepChoice' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-choice.db')
        $script:ids = Initialize-SqlWizardTestStepChoice -Data $script:data -Root $TestDrive
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Choice'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Returns the steps of step 9 for the draft of the signed-in reader' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $choices = @(Get-SqlWizardAppStepChoice -DefinitionId $script:version.DefinitionId)

        @($choices | Where-Object -FilterScript { -not $_.BuiltIn }).Name | Should -Be @('First', 'Second')
        @($choices | Where-Object -FilterScript { $_.BuiltIn }).Count | Should -BeGreaterThan 0
    }

    It 'Reports the definition as not found to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        { Get-SqlWizardAppStepChoice -DefinitionId $script:version.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }
}