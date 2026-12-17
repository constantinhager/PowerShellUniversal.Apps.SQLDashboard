BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# System.DirectoryServices is Windows only. A real search needs a domain, so the unit test covers the failure path;
# the lab check of step 6 covers a real search.
Describe 'Find-SqlWizardSpnHolder' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Throws when the domain cannot be reached, so the caller can explain it' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            { Find-SqlWizardSpnHolder -Domain 'sqlwizard-unit-test.invalid' -Spn 'MSSQLSvc/SQL01.sqlwizard-unit-test.invalid:1433' } | Should -Throw
        }
    }
}
