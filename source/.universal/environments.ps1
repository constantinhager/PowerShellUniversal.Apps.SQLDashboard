$newPSUEnvironmentParameters = @{
    Name        = 'SqlInstallWizard'
    Type        = 'PowerShell7'
    Description = 'Dedicated PowerShell 7 process for the SQL Server install wizard app, so no other app shares its assemblies.'
    # Only the app token the admin page uses to create customer roles (plan P9).
    Variables   = @('SqlWizardAppToken')
}
New-PSUEnvironment @newPSUEnvironmentParameters
