BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardToolLatestCommit' -Tag 'Unit' {
    BeforeEach {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock { $script:SqlWizardToolLatestCommit = @{} }
    }

    It 'Returns the head of the branch the page downloads' {
        Mock -ModuleName $script:moduleName -CommandName Invoke-RestMethod -MockWith {
            [pscustomobject]@{ sha = '94c281ae29c042330ccf71246090bc4267caae7c'; commit = [pscustomobject]@{ committer = [pscustomobject]@{ date = '2026-12-08T17:28:08Z' } } }
        }

        $latest = InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-SqlWizardToolLatestCommit -Name 'FirstResponderKit' }

        $latest.Sha | Should -Be '94c281ae29c042330ccf71246090bc4267caae7c'
        $latest.Date | Should -Be ([datetime]::new(2026, 12, 8, 17, 28, 8, [System.DateTimeKind]::Utc))
        $latest.Error | Should -BeNullOrEmpty
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://api.github.com/repos/BrentOzarULTD/SQL-Server-First-Responder-Kit/commits/main' -and $TimeoutSec -eq 10
        }
    }

    It 'Keeps an answer for an hour and asks again with -Force' {
        Mock -ModuleName $script:moduleName -CommandName Invoke-RestMethod -MockWith {
            [pscustomobject]@{ sha = '40ac17b8e61a9ae8ead6410ec51c74a480636ea0'; commit = [pscustomobject]@{ committer = [pscustomobject]@{ date = '2026-11-01T10:00:00Z' } } }
        }

        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $null = Get-SqlWizardToolLatestCommit -Name 'WhoIsActive'
            $null = Get-SqlWizardToolLatestCommit -Name 'WhoIsActive'
        }
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-RestMethod -Times 1 -Exactly

        InModuleScope -ModuleName $script:moduleName -ScriptBlock { $null = Get-SqlWizardToolLatestCommit -Name 'WhoIsActive' -Force }
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-RestMethod -Times 2 -Exactly
    }

    It 'Reports why GitHub gave no answer and keeps the failure' {
        Mock -ModuleName $script:moduleName -CommandName Invoke-RestMethod -MockWith { throw 'No such host is known.' }

        $latest = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $null = Get-SqlWizardToolLatestCommit -Name 'MaintenanceSolution'
            Get-SqlWizardToolLatestCommit -Name 'MaintenanceSolution'
        }

        $latest.Sha | Should -BeNullOrEmpty
        $latest.Error | Should -BeLike '*could not ask GitHub (https://api.github.com/repos/olahallengren/sql-server-maintenance-solution/commits/main)*No such host is known.*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-RestMethod -Times 1 -Exactly
    }
}
