$newPSUEnvironmentParameters = @{
    Name        = 'SqlInstallWizard'
    Type        = 'PowerShell7'
    Description = 'Dedicated PowerShell 7 process for the SQL Server install wizard app, so no other app shares its assemblies.'
}
New-PSUEnvironment @newPSUEnvironmentParameters
