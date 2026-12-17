# Daily backup of the wizard database (spec A5); .universal/schedules.ps1 runs it.
# It runs in the app's own PowerShell 7 environment, which loads the module's SQLite library.
$newPSUScriptParameters = @{
    Module      = 'PowerShellUniversal.Apps.SQLDashboard'
    Command     = 'Backup-SqlWizardDatabase'
    Environment = 'SqlInstallWizard'
    Description = 'Backs up the SQL Server install wizard database with VACUUM INTO and deletes backups past the retention period.'
}
New-PSUScript @newPSUScriptParameters
