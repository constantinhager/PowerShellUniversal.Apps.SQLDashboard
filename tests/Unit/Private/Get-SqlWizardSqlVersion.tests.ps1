BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# Spec acceptance criterion 5: only supported SQL versions appear, tested with fixed days.
Describe 'Get-SqlWizardSqlVersion' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'versions.db')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText @'
INSERT INTO SqlVersion (Version, Name, ExtendedEnd, DbatoolsSupported) VALUES
    ('2016', 'SQL Server 2016', '2026-07-14', 1),
    ('2099', 'SQL Server 2099', '2110-01-01', 0);
'@
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Offers <Expected> on <Day>' -ForEach @(
        @{ Day = '2026-07-14'; Expected = '2016, 2017, 2019, 2022, 2025' }
        @{ Day = '2026-07-15'; Expected = '2017, 2019, 2022, 2025' }
        @{ Day = '2027-10-12'; Expected = '2017, 2019, 2022, 2025' }
        @{ Day = '2027-10-13'; Expected = '2019, 2022, 2025' }
    ) {
        $versions = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Day = [datetime]$Day } -ScriptBlock {
            param ($Data, $Day)
            Get-SqlWizardSqlVersion -Context $Data.ContosoReader -AsOf $Day
        }

        ($versions.Version -join ', ') | Should -Be $Expected
    }

    It 'Warns about versions within 12 months of their last supported day' {
        $versions = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardSqlVersion -Context $Data.ContosoReader -AsOf ([datetime]'2026-12-10')
        }

        ($versions | Where-Object -Property EndOfSupportWarning).Version | Should -Be @('2017')
        ($versions | Where-Object -Property Version -EQ '2017').DaysLeft | Should -Be 306
    }

    It 'Lists versions that are not offered only on request' {
        $versions = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardSqlVersion -Context $Data.Admin -AsOf ([datetime]'2026-12-10') -IncludeUnavailable
        }

        ($versions | Where-Object -Property IsAvailable -EQ $false).Version | Should -Be @('2016', '2099')
    }
}
