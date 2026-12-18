BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Format-SqlWizardProfileSettingValue' -Tag 'Unit' {
    It 'Shows <Case> as <Expected>' -ForEach @(
        @{ Case = 'a list'; Value = @('LAB\SQL-Admins', 'LAB\DBA'); Expected = 'LAB\SQL-Admins, LAB\DBA' }
        @{ Case = 'true'; Value = $true; Expected = 'Yes' }
        @{ Case = 'false'; Value = $false; Expected = 'No' }
        @{ Case = 'an account'; Value = @{ type = 'DomainUser'; name = 'LAB\sqlsvc'; secretName = 'SqlSvcPassword' }; Expected = 'DomainUser | LAB\sqlsvc | SqlSvcPassword' }
        @{ Case = 'a number'; Value = 1433; Expected = '1433' }
        @{ Case = 'null'; Value = $null; Expected = '' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Value = $Value; Expected = $Expected } -ScriptBlock {
            param ($Value, $Expected)
            Format-SqlWizardProfileSettingValue -Value $Value | Should -BeExactly $Expected
        }
    }
}