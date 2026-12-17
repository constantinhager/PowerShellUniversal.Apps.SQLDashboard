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
Describe 'Backup-SqlWizardDatabase' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $script:databasePath = Join-Path -Path $script:folder -ChildPath 'wizard.db'
        $script:backupPath = Join-Path -Path $script:folder -ChildPath 'backups'
        $null = Initialize-SqlWizardTestDatabase -DatabasePath $script:databasePath
    }

    It 'Writes a backup that holds the same rows as the database' {
        $result = Backup-SqlWizardDatabase -DatabasePath $script:databasePath -BackupPath $script:backupPath -RetentionDays 14

        $result.BackupFile | Should -Exist
        Split-Path -Path $result.BackupFile -Leaf | Should -Match '^wizard-\d{8}-\d{6}\.db$'
        $result.SizeBytes | Should -BeGreaterThan 0
        foreach ($table in 'Customer', 'CustomerRole', 'SqlVersion', 'SchemaVersion') {
            Get-SqlWizardTestRowCount -DatabasePath $result.BackupFile -Table $table | Should -Be (Get-SqlWizardTestRowCount -DatabasePath $script:databasePath -Table $table)
        }
    }

    It 'Deletes backups past the retention period and keeps newer ones' {
        $null = New-Item -Path $script:backupPath -ItemType Directory
        $old = New-Item -Path (Join-Path -Path $script:backupPath -ChildPath 'wizard-20260101-020000.db') -ItemType File
        $old.LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-20)
        $recent = New-Item -Path (Join-Path -Path $script:backupPath -ChildPath 'wizard-20261210-020000.db') -ItemType File
        $recent.LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-5)
        $other = New-Item -Path (Join-Path -Path $script:backupPath -ChildPath 'notes.db') -ItemType File
        $other.LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-100)

        $result = Backup-SqlWizardDatabase -DatabasePath $script:databasePath -BackupPath $script:backupPath -RetentionDays 14

        $result.RemovedBackups | Should -Be @($old.FullName)
        $old.FullName | Should -Not -Exist
        $recent.FullName | Should -Exist
        $other.FullName | Should -Exist
    }

    It 'Deletes no backup when the backup fails' {
        $null = New-Item -Path $script:backupPath -ItemType Directory
        $old = New-Item -Path (Join-Path -Path $script:backupPath -ChildPath 'wizard-20260101-020000.db') -ItemType File
        $old.LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-30)
        Mock -ModuleName $script:moduleName -CommandName Invoke-SqlWizardQuery -MockWith { throw 'disk full' }

        { Backup-SqlWizardDatabase -DatabasePath $script:databasePath -BackupPath $script:backupPath -RetentionDays 14 } | Should -Throw -ExpectedMessage '*disk full*'

        $old.FullName | Should -Exist
    }

    It 'Writes and deletes nothing with -WhatIf' {
        $result = Backup-SqlWizardDatabase -DatabasePath $script:databasePath -BackupPath $script:backupPath -RetentionDays 14 -WhatIf

        $result.BackupFile | Should -BeNullOrEmpty
        $script:backupPath | Should -Not -Exist
    }

    It 'Stops when the database does not exist' {
        { Backup-SqlWizardDatabase -DatabasePath (Join-Path -Path $script:folder -ChildPath 'missing.db') -BackupPath $script:backupPath -RetentionDays 14 } |
            Should -Throw -ExpectedMessage '*does not exist*'
    }
}
