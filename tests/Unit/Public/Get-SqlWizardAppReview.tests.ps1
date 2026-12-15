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
Describe 'Get-SqlWizardAppReview' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-review.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Review'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Returns the review for the signed-in reader without the right to save' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $review = Get-SqlWizardAppReview -DefinitionId $script:version.DefinitionId

        $review.Definition.Name | Should -Be 'SQL-Review'
        $review.Errors.Count | Should -Be 0
        $review.CanSave | Should -BeFalse
    }

    It 'Reports the definition as not found to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        { Get-SqlWizardAppReview -DefinitionId $script:version.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }
}
