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
Describe 'Update-SqlWizardDatabase' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:path = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid()).db"
    }

    It 'Creates the schema and the seed data in a new database' {
        $result = Update-SqlWizardDatabase -DatabasePath $script:path

        $result.AppliedMigrations | Should -Be @('0001-initial.sql', '0002-customer-deactivation.sql', '0003-software-requirement.sql', '0004-customer-ssms-layout.sql', '0005-profile-administration.sql', '0006-customer-admin-role.sql', '0007-profile-layers.sql', '0008-version-layers.sql', '0009-policies.sql', '0010-step-library.sql', '0011-step-maintainer-role.sql', '0012-step-selection-mode.sql', '0013-owner-teams.sql', '0014-prerequisite-requests.sql', '0015-signing-keys.sql', '0016-check-results.sql', '0017-direct-verification.sql', '0018-node-inventory.sql', '0019-customer-software.sql')
        $result.SchemaVersion | Should -Be '0019-customer-software.sql'
        $result.SeedRowsInserted | Should -Be 5
        Get-SqlWizardTestRowCount -DatabasePath $script:path -Table SqlVersion | Should -Be 4
        Get-SqlWizardTestRowCount -DatabasePath $script:path -Table BaselineProfile | Should -Be 1
    }

    It 'Changes nothing on a second run' {
        $null = Update-SqlWizardDatabase -DatabasePath $script:path

        $second = Update-SqlWizardDatabase -DatabasePath $script:path

        $second.AppliedMigrations | Should -BeNullOrEmpty
        $second.SeedRowsInserted | Should -Be 0
        Get-SqlWizardTestRowCount -DatabasePath $script:path -Table SchemaVersion | Should -Be 19
    }

    It 'Keeps the data when the database is reopened and migrated again' {
        $null = Initialize-SqlWizardTestDatabase -DatabasePath $script:path

        $null = Update-SqlWizardDatabase -DatabasePath $script:path

        Get-SqlWizardTestRowCount -DatabasePath $script:path -Table Customer | Should -Be 2
        Get-SqlWizardTestRowCount -DatabasePath $script:path -Table CustomerRole | Should -Be 3
    }

    It 'Stops when an applied migration has changed' {
        $null = Update-SqlWizardDatabase -DatabasePath $script:path
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)
            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText "UPDATE SchemaVersion SET Hash = 'changed';"
            }
            finally {
                $connection.Dispose()
            }
        }

        { Update-SqlWizardDatabase -DatabasePath $script:path } | Should -Throw '*changed after it was applied*'
    }

    It 'Stops when the database has a migration this module version does not know' {
        $null = Update-SqlWizardDatabase -DatabasePath $script:path
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:path } -ScriptBlock {
            param ($Path)
            $connection = Open-SqlWizardConnection -DatabasePath $Path
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText "INSERT INTO SchemaVersion (Name, Hash, AppliedAt) VALUES ('9999-future.sql', 'x', 'x');"
            }
            finally {
                $connection.Dispose()
            }
        }

        { Update-SqlWizardDatabase -DatabasePath $script:path } | Should -Throw '*does not know*9999-future.sql*'
    }

    It 'Applies nothing with -WhatIf' {
        $result = Update-SqlWizardDatabase -DatabasePath $script:path -WhatIf

        $result.AppliedMigrations | Should -BeNullOrEmpty
        (Update-SqlWizardDatabase -DatabasePath $script:path).AppliedMigrations | Should -Be @('0001-initial.sql', '0002-customer-deactivation.sql', '0003-software-requirement.sql', '0004-customer-ssms-layout.sql', '0005-profile-administration.sql', '0006-customer-admin-role.sql', '0007-profile-layers.sql', '0008-version-layers.sql', '0009-policies.sql', '0010-step-library.sql', '0011-step-maintainer-role.sql', '0012-step-selection-mode.sql', '0013-owner-teams.sql', '0014-prerequisite-requests.sql', '0015-signing-keys.sql', '0016-check-results.sql', '0017-direct-verification.sql', '0018-node-inventory.sql', '0019-customer-software.sql')
    }
}
