function Enable-SqlWizardLogging {
    <#
    .SYNOPSIS
        Writes the app's PSFramework messages to a daily JSON log file.

    .DESCRIPTION
        Enables the PSFramework logfile provider instance SqlInstallWizard,
        which writes every message of this module up to the Verbose level as
        one JSON line, with UTC ISO 8601 times, to app-<date>.json in the
        folder of the setting SqlInstallWizard.Logging.Path, and deletes
        files older than SqlInstallWizard.Logging.RetentionDays days. Calling
        it again only updates the instance.

    .EXAMPLE
        Enable-SqlWizardLogging

        Starts the app log before the app's pages are built.

    .OUTPUTS
        None
    #>
    [CmdletBinding()]
    param ()

    $logPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Logging.Path'
    $null = New-Item -Path $logPath -ItemType Directory -Force

    $providerParameters = @{
        Name             = 'logfile'
        InstanceName     = 'SqlInstallWizard'
        FilePath         = Join-Path -Path $logPath -ChildPath 'app-%date%.json'
        FileType         = 'Json'
        JsonCompress     = $true
        JsonNoComma      = $true
        UTC              = $true
        TimeFormat       = 'yyyy-MM-ddTHH:mm:ss.fffZ'
        Headers          = @('Timestamp', 'Level', 'Message', 'Tags', 'Data', 'FunctionName', 'ComputerName')
        IncludeModules   = @($MyInvocation.MyCommand.Module.Name)
        MaxLevel         = 5
        LogRotatePath    = Join-Path -Path $logPath -ChildPath 'app-*.json'
        LogRetentionTime = '{0}d' -f (Get-PSFConfigValue -FullName 'SqlInstallWizard.Logging.RetentionDays')
        Enabled          = $true
    }
    Set-PSFLoggingProvider @providerParameters
}
