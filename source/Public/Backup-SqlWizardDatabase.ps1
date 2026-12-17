function Backup-SqlWizardDatabase {
    <#
    .SYNOPSIS
        Backs up the SQL Server install wizard database with VACUUM INTO.

    .DESCRIPTION
        Writes a consistent copy of the SQLite database to the backup folder
        with VACUUM INTO, which works while the app keeps using the database.
        The file is named wizard-<yyyyMMdd-HHmmss>.db in UTC. Afterwards it
        deletes backups named wizard-*.db that are older than the retention
        period. A failed backup stops before that, so the older backups stay.
        The PSU schedule in .universal/schedules.ps1 runs this command daily;
        an administrator can also run it on the PSU host before an upgrade.
        Restore a backup by stopping PSU, deleting the database's -wal and
        -shm files, and copying the backup over the database.

    .PARAMETER DatabasePath
        Full path of the SQLite database. Defaults to the setting
        SqlInstallWizard.Database.Path.

    .PARAMETER BackupPath
        Folder that receives the backups. Defaults to the setting
        SqlInstallWizard.Backup.Path, %ProgramData%\SqlInstallWizard\backups.
        The folder is created when it does not exist.

    .PARAMETER RetentionDays
        Number of days a backup is kept. Defaults to the setting
        SqlInstallWizard.Backup.RetentionDays, 14.

    .EXAMPLE
        Backup-SqlWizardDatabase

        Backs up the database to the default backup folder and removes backups older than 14 days.

    .EXAMPLE
        Backup-SqlWizardDatabase -BackupPath 'E:\Backup\SqlInstallWizard' -RetentionDays 30 -WhatIf

        Shows the backup and the deletions without writing or deleting a file.

    .OUTPUTS
        System.Management.Automation.PSCustomObject

        The backup file, its size, and the backups this run deleted.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $BackupPath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Backup.Path'),

        [Parameter()]
        [ValidateRange(1, 3650)]
        [int]
        $RetentionDays = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Backup.RetentionDays')
    )

    if (-not (Test-Path -LiteralPath $DatabasePath -PathType Leaf)) {
        throw "The database '$DatabasePath' does not exist, so there is nothing to back up."
    }

    $backupFile = Join-Path -Path $BackupPath -ChildPath ('wizard-{0:yyyyMMdd-HHmmss}.db' -f [datetime]::UtcNow)
    if (Test-Path -LiteralPath $backupFile) {
        throw "The backup '$backupFile' exists already; run the backup again in a second."
    }

    $written = $false
    if ($PSCmdlet.ShouldProcess($backupFile, "Back up $DatabasePath")) {
        if (-not (Test-Path -LiteralPath $BackupPath)) {
            $null = New-Item -Path $BackupPath -ItemType Directory -Force
        }

        $connection = Open-SqlWizardConnection -DatabasePath $DatabasePath
        try {
            # VACUUM INTO takes a string expression, so the path is a bound parameter.
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'VACUUM INTO $Path;' -Parameter @{ Path = $backupFile }
        }
        finally {
            $connection.Dispose()
        }
        $written = $true
        Write-PSFMessage -Level Verbose -Message "Backed up $DatabasePath to $backupFile." -Tag 'Database', 'Backup' -Data @{ DatabasePath = $DatabasePath; BackupFile = $backupFile }
    }

    # The newest backup always stays, also with -WhatIf, where nothing new was written.
    $backups = @(Get-ChildItem -LiteralPath $BackupPath -Filter 'wizard-*.db' -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTimeUtc -Descending)
    $cutoff = [datetime]::UtcNow.AddDays(-$RetentionDays)
    $removed = [System.Collections.Generic.List[string]]::new()
    foreach ($oldBackup in ($backups | Select-Object -Skip 1 | Where-Object -FilterScript { $_.LastWriteTimeUtc -lt $cutoff })) {
        if ($PSCmdlet.ShouldProcess($oldBackup.FullName, "Delete backup older than $RetentionDays days")) {
            Remove-Item -LiteralPath $oldBackup.FullName -Force
            $removed.Add($oldBackup.FullName)
        }
    }

    [pscustomobject]@{
        PSTypeName     = 'SqlWizard.DatabaseBackup'
        DatabasePath   = $DatabasePath
        BackupFile     = if ($written) { $backupFile } else { $null }
        SizeBytes      = if ($written) { (Get-Item -LiteralPath $backupFile).Length } else { $null }
        RemovedBackups = [string[]]$removed.ToArray()
    }
}
