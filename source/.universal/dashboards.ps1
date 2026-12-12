$newPSUAppParameters = @{
    Name          = 'SQL Server Install Wizard'
    BaseUrl       = '/sql-install-wizard'
    Module        = 'PowerShellUniversal.Apps.SQLDashboard'
    Command       = 'New-UDSQLDashboardApp'
    # Dedicated PowerShell 7 environment from .universal/environments.ps1 (spec A7).
    Environment   = 'SqlInstallWizard'
    Authenticated = $true
    Role          = @('SqlWizard-User', 'Administrator')
}
New-PSUApp @newPSUAppParameters
