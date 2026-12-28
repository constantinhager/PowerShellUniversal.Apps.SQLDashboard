BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Add-SqlWizardToolGitHubStatus' -Tag 'Unit' {
    It 'Adds Current, Newer with a compare link, Unknown, and Missing' {
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -MockWith { [pscustomobject]@{ Sha = 'b' * 40; Date = [datetime]'2026-12-22'; Error = $null } }
        $archives = @(
            [pscustomobject]@{ Name = 'MaintenanceSolution'; Present = $true; Commit = 'b' * 40; Repository = 'olahallengren/sql-server-maintenance-solution' }
            [pscustomobject]@{ Name = 'WhoIsActive'; Present = $true; Commit = 'a' * 40; Repository = 'amachanic/sp_whoisactive' }
            [pscustomobject]@{ Name = 'FirstResponderKit'; Present = $true; Commit = $null; Repository = 'BrentOzarULTD/SQL-Server-First-Responder-Kit' }
            [pscustomobject]@{ Name = 'FirstResponderKit'; Present = $false; Commit = $null; Repository = 'BrentOzarULTD/SQL-Server-First-Responder-Kit' }
        )

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Archives = $archives } -ScriptBlock {
            param ($Archives)
            $Archives | Add-SqlWizardToolGitHubStatus
        }

        $result.GitHubStatus | Should -Be @('Current', 'Newer', 'Unknown', 'Missing')
        $result[1].CompareUrl | Should -BeExactly "https://github.com/amachanic/sp_whoisactive/compare/$('a' * 40)...$('b' * 40)"
    }

    It 'Asks GitHub once after a failure and marks every archive NotChecked' {
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -MockWith { [pscustomobject]@{ Sha = $null; Date = $null; Error = 'No internet.' } }
        $archives = @(
            [pscustomobject]@{ Name = 'MaintenanceSolution'; Present = $true; Commit = $null; Repository = 'x/y' }
            [pscustomobject]@{ Name = 'WhoIsActive'; Present = $true; Commit = $null; Repository = 'x/z' }
        )

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Archives = $archives } -ScriptBlock {
            param ($Archives)
            $Archives | Add-SqlWizardToolGitHubStatus
        }

        $result.GitHubStatus | Should -Be @('NotChecked', 'NotChecked')
        $result[1].GitHubError | Should -BeExactly 'No internet.'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-SqlWizardToolLatestCommit -Times 1 -Exactly
    }
}
