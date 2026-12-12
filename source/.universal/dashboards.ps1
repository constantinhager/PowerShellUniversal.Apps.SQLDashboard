$newPSUAppParameters = @{
    Name          = 'SQL Server Install Wizard'
    BaseUrl       = '/sql-install-wizard'
    Module        = 'PowerShellUniversal.Apps.SQLDashboard'
    Command       = 'New-UDSQLDashboardApp'
    # Separate PSU PowerShell 7 environment (spec A7); name confirmed on LAB.
    Environment   = 'PowerShell 7'
    Authenticated = $true
    Role          = @('SqlWizard-User', 'Administrator')
}
New-PSUApp @newPSUAppParameters
