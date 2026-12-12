BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native library is the Windows x64 build.
Describe 'Test-SqlWizardSqlite' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:databasePath = Join-Path -Path $TestDrive -ChildPath 'spike\spike-s1.db'
    }

    It 'Creates the database folder and writes one row in WAL mode' {
        $result = Test-SqlWizardSqlite -DatabasePath $script:databasePath

        $result.RowCount | Should -Be 1
        $result.JournalMode | Should -Be 'wal'
        $result.SqliteVersion | Should -Match '^3\.'
        $script:databasePath | Should -Exist
    }

    It 'Adds a row on every run' {
        $result = Test-SqlWizardSqlite -DatabasePath $script:databasePath

        $result.RowCount | Should -Be 2
    }

    It 'Reports the loaded Microsoft.Data.Sqlite assembly' {
        $result = Test-SqlWizardSqlite -DatabasePath $script:databasePath

        $result.SqliteAssemblies | Where-Object -FilterScript { $_ -like 'Microsoft.Data.Sqlite 10.0.10.0 *' } | Should -Not -BeNullOrEmpty
    }
}
