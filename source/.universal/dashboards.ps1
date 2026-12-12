$newPSUAppParameters = @{
    Name          = 'SQL Server Install Wizard'
    BaseUrl       = '/sql-install-wizard'
    Module        = 'PowerShellUniversal.Apps.SQLDashboard'
    Command       = 'New-UDSQLDashboardApp'
    # Spike S1 fixes the environment.
    Environment   = 'Integrated'
    Authenticated = $true
    Role          = @('SqlWizard-User', 'Administrator')
}
New-PSUApp @newPSUAppParameters
