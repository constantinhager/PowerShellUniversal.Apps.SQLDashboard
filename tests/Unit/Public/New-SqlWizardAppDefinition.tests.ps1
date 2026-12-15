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
Describe 'New-SqlWizardAppDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'new-definition.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Creates the definition with the user as owner and a first draft at step 1' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $definition = New-SqlWizardAppDefinition -CustomerId $script:data.ContosoId -Name 'SQL-DEV-01' -Confirm:$false

        $definition.Owner | Should -Be 'alice'
        $definition.Status | Should -Be 'Draft'
        $state = Get-SqlWizardAppDraft -DefinitionId $definition.Id
        $state.Source | Should -Be 'Draft'
        $state.CurrentStep | Should -Be 1
    }

    It 'Refuses <Name>' -ForEach @(
        @{ Name = 'a Reader of the customer'; User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Definition = 'SQL-READER'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'an invalid name'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Definition = 'SQL 01'; Exception = [System.ArgumentException] }
    ) {
        { New-SqlWizardAppDefinition -CustomerId $script:data.ContosoId -Name $Definition -Confirm:$false } | Should -Throw -ExceptionType $Exception
    }
}
