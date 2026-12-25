BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardRoleDescription' -Tag 'Unit' {
    It 'Describes the <Permission> role' -ForEach @(
        @{ Permission = 'Read'; Expected = 'SQL Server install wizard: view the definitions and packages of customer Contoso.' }
        @{ Permission = 'Author'; Expected = 'SQL Server install wizard: run the wizard and generate packages for customer Contoso.' }
        @{ Permission = 'Admin'; Expected = 'SQL Server install wizard: change the profiles of, run the wizard for, and generate packages for customer Contoso.' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Permission = $Permission; Expected = $Expected } -ScriptBlock {
            param ($Permission, $Expected)
            Get-SqlWizardRoleDescription -Permission $Permission -CustomerName 'Contoso' | Should -BeExactly $Expected
        }
    }

    It 'Describes the role of an owner team with and without the team name' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Get-SqlWizardRoleDescription -Permission OwnerTeam -CustomerName 'Contoso' -TeamName 'AD' | Should -BeExactly 'SQL Server install wizard: see and complete the prerequisite requests for the owner team AD of customer Contoso.'
            Get-SqlWizardRoleDescription -Permission OwnerTeam -CustomerName 'Contoso' | Should -BeExactly 'SQL Server install wizard: see and complete the prerequisite requests for an owner team of customer Contoso.'
        }
    }
}