function New-UDSQLDashboardApp {
    <#
    .SYNOPSIS
        Returns the SQL Server install wizard app for PowerShell Universal.

    .DESCRIPTION
        Builds the PowerShell Universal app of the SQL Server install wizard
        from dashboards/App.ps1 in the module folder, after enabling the app
        log and bringing the database to the module's schema version.
        PowerShell Universal calls this command through the New-PSUApp
        registration in .universal/dashboards.ps1 when it loads the app.

    .EXAMPLE
        New-PSUApp -Name 'SQL Dashboard' -BaseUrl '/sql-dashboard' -Module 'PowerShellUniversal.Apps.SQLDashboard' -Command 'New-UDSQLDashboardApp'

        Registers the app in PowerShell Universal; the app calls New-UDSQLDashboardApp to build its pages.

    .OUTPUTS
        System.Object

        The app definition returned by New-UDApp.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Builds an in-memory app definition; changes no state.'
    )]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param ()

    $moduleBase = $MyInvocation.MyCommand.Module.ModuleBase
    $appPath = Join-Path -Path (Join-Path -Path $moduleBase -ChildPath 'dashboards') -ChildPath 'App.ps1'

    Enable-SqlWizardLogging
    # Creates the database on first start and applies new migrations after a module update.
    $null = Update-SqlWizardDatabase
    & $appPath
}
