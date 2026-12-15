BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAppCollation' -Tag 'Unit' {
    It 'Returns the collation names without the comment lines' {
        $collations = @(Get-SqlWizardAppCollation)

        $collations.Count | Should -BeGreaterThan 1000
        $collations | Should -Contain 'Latin1_General_CI_AS'
        $collations | Should -Contain 'SQL_Latin1_General_CP1_CI_AS'
        @($collations | Where-Object -FilterScript { $_ -notmatch '^[A-Za-z0-9_]+$' }) | Should -BeNullOrEmpty
    }

    It 'Returns only names the step 3 validation accepts' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            @(Get-SqlWizardAppCollation | Where-Object -FilterScript { Test-SqlWizardValue -Kind Collation -Value $_ }) | Should -BeNullOrEmpty
        }
    }
}
