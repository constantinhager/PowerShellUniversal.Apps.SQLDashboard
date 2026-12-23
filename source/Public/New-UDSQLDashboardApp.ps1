function New-UDSQLDashboardApp {
    <#
    .SYNOPSIS
        Returns the SQL Server install wizard app for PowerShell Universal.

    .DESCRIPTION
        Builds the PowerShell Universal app of the SQL Server install wizard
        from dashboards/App.ps1 in the module folder, after enabling the app
        log, restricting the data folders to the PSU service account and
        administrators, and bringing the database to the module's schema
        version.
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
    # PSU starts the app as its service account, so the ACL names that account (spec A5).
    $dataFolders = @(
        Split-Path -Path (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path') -Parent
        Get-PSFConfigValue -FullName 'SqlInstallWizard.Package.OutputPath'
        Get-PSFConfigValue -FullName 'SqlInstallWizard.Backup.Path'
        Get-PSFConfigValue -FullName 'SqlInstallWizard.Logging.Path'
        Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath'
    )
    try {
        $null = Set-SqlWizardDataFolderAcl -Path $dataFolders
    }
    catch {
        # The app still starts; the warning in the app log names the folders to fix.
        Write-PSFMessage -Level Warning -Message "Could not restrict the ACL of the data folders $($dataFolders -join ', '): $($_.Exception.Message)" -Tag 'DataFolder' -ErrorRecord $_
    }
    # Creates the database on first start and applies new migrations after a module update.
    $null = Update-SqlWizardDatabase
    try {
        # The library starts with the sample step module (spec Q7, plan P37).
        $null = Initialize-SqlWizardStepLibrary -Confirm:$false
    }
    catch {
        # The app still starts; only the sample step is missing until the next start.
        Write-PSFMessage -Level Warning -Message "Could not import the sample step module: $($_.Exception.Message)" -Tag 'StepLibrary' -ErrorRecord $_
    }
    & $appPath
}
