BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Format-SqlWizardSettingValue' -Tag 'Unit' {
    It 'Shows <Name> = <Expected>' -ForEach @(
        @{ Name = 'engineAccount'; Value = @{ type = 'Virtual' }; Expected = 'Virtual account' }
        @{ Name = 'agentAccount'; Value = @{ type = 'Gmsa'; name = 'CONTOSO\sqlagt$' }; Expected = 'gMSA CONTOSO\sqlagt$' }
        @{ Name = 'engineAccount'; Value = @{ type = 'DomainUser'; name = 'CONTOSO\sqlsvc'; secretName = 'sql-svc' }; Expected = 'Domain user CONTOSO\sqlsvc, password from secret sql-svc' }
        @{ Name = 'features'; Value = @('Engine', 'FullText'); Expected = 'Database Engine, Full-Text Search' }
        @{ Name = 'optionalTools'; Value = @(); Expected = 'none' }
        @{ Name = 'optionalTools'; Value = @('WhoIsActive'); Expected = 'sp_WhoIsActive' }
        @{ Name = 'sysadminGroups'; Value = @('CONTOSO\SQL-Admins', 'CONTOSO\DBA'); Expected = 'CONTOSO\SQL-Admins, CONTOSO\DBA' }
        @{ Name = 'openFirewall'; Value = $true; Expected = 'Yes' }
        @{ Name = 'registerSpn'; Value = $false; Expected = 'No' }
        @{ Name = 'maxMemoryMB'; Value = 2048; Expected = '2048 MB' }
        @{ Name = 'tempDbFileSizeMB'; Value = 64; Expected = '64 MB' }
        @{ Name = 'maxDop'; Value = 2; Expected = '2' }
        @{ Name = 'maxDop'; Value = $null; Expected = 'computed at run time' }
        @{ Name = 'instanceName'; Value = 'MSSQLSERVER'; Expected = 'MSSQLSERVER (default instance)' }
        @{ Name = 'instanceName'; Value = 'SALES'; Expected = 'SALES' }
        @{ Name = 'authenticationMode'; Value = 'Windows'; Expected = 'Windows authentication' }
        @{ Name = 'mediaMode'; Value = 'Copy'; Expected = 'Copy to each node' }
        @{ Name = 'dataPath'; Value = 'S:\MSSQL\Data'; Expected = 'S:\MSSQL\Data' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Name = $Name; Value = $Value } -ScriptBlock {
            param ($Name, $Value)
            Format-SqlWizardSettingValue -Name $Name -Value $Value
        } | Should -BeExactly $Expected
    }

    It 'Shows a value that comes from the pipeline like the plain value' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            @('Mixed') | ForEach-Object -Process { Format-SqlWizardSettingValue -Name 'authenticationMode' -Value $_ } | Should -Be 'Mixed mode (Windows and SQL Server logins)'
        }
    }

    It 'Falls back to compact JSON for an unknown object' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Format-SqlWizardSettingValue -Name 'custom' -Value @{ a = 1 }
        } | Should -BeExactly '{"a":1}'
    }
}
