# Daily backup of the wizard database (spec A5); .universal/schedules.ps1 runs it.
# It runs in the app's own PowerShell 7 environment, which loads the module's SQLite library.
$newPSUScriptParameters = @{
    Module      = 'PowerShellUniversal.Apps.SQLDashboard'
    Command     = 'Backup-SqlWizardDatabase'
    Environment = 'SqlInstallWizard'
    Description = 'Backs up the SQL Server install wizard database with VACUUM INTO and deletes backups past the retention period.'
}
New-PSUScript @newPSUScriptParameters

# Direct verification channel (phase 2 plan P23, WP16 slice 3); .universal/schedules.ps1 runs it every 15 minutes.
# It asks AD as the PSU service account, read-only, with the ActiveDirectory module of the PSU host.
$newPSUScriptParameters = @{
    Module      = 'PowerShellUniversal.Apps.SQLDashboard'
    Command     = 'Invoke-SqlWizardScheduledVerification'
    Environment = 'SqlInstallWizard'
    Description = 'Checks the open owner team requests of definitions with the direct channel against Active Directory.'
}
New-PSUScript @newPSUScriptParameters
