# Daily database backup at 02:00 server time (spec A5); the script comes from .universal/scripts.ps1.
$newPSUScheduleParameters = @{
    Name        = 'SQL Install Wizard database backup'
    Script      = 'PowerShellUniversal.Apps.SQLDashboard\Backup-SqlWizardDatabase'
    Cron        = '0 2 * * *'
    Environment = 'SqlInstallWizard'
    Description = 'Backs up the SQL Server install wizard database once a day.'
}
New-PSUSchedule @newPSUScheduleParameters

# Direct verification every 15 minutes (phase 2 plan P23, spec N10); the script comes from .universal/scripts.ps1.
$newPSUScheduleParameters = @{
    Name        = 'SQL Install Wizard direct verification'
    Script      = 'PowerShellUniversal.Apps.SQLDashboard\Invoke-SqlWizardScheduledVerification'
    Cron        = '*/15 * * * *'
    Environment = 'SqlInstallWizard'
    Description = 'Checks the owner team requests of definitions with the direct channel against Active Directory.'
}
New-PSUSchedule @newPSUScheduleParameters
