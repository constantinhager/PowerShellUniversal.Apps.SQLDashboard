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
Describe 'Open-SqlWizardConnection' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Creates the folder and opens the database in WAL mode with foreign keys and a busy timeout' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = (Join-Path -Path $TestDrive -ChildPath 'sub\folder\open.db') } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'PRAGMA journal_mode;' | Should -Be 'wal'
                Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'PRAGMA foreign_keys;' | Should -Be 1
                Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'PRAGMA busy_timeout;' | Should -Be 5000
            }
            finally {
                $connection.Dispose()
            }

            $Path | Should -Exist
        }
    }

    It 'Releases the database file when the connection is disposed' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = (Join-Path -Path $TestDrive -ChildPath 'release.db') } -ScriptBlock {
            param ($Path)

            $connection = Open-SqlWizardConnection -DatabasePath $Path
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'CREATE TABLE T (Value TEXT);'
            $connection.Dispose()

            { Remove-Item -LiteralPath $Path -ErrorAction Stop } | Should -Not -Throw
        }
    }
}
