# Configuration of the app, read with Get-PSFConfigValue. An administrator
# overrides a value for the PSU service with Set-PSFConfig and
# Register-PSFConfig -Scope SystemDefault; -Initialize keeps such values.
$sqlWizardDataRoot = Join-Path -Path ([System.Environment]::GetFolderPath('CommonApplicationData')) -ChildPath 'SqlInstallWizard'

Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Database.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'wizard.db') -Initialize -Validation 'string' -Description 'Path of the SQLite database of the wizard.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Package.OutputPath' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'packages') -Initialize -Validation 'string' -Description 'Folder that receives the generated install packages.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Logging.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'logs') -Initialize -Validation 'string' -Description 'Folder of the app log files, written as JSON lines by the PSFramework logfile provider.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Logging.RetentionDays' -Value 90 -Initialize -Validation 'integerpositive' -Description 'Number of days the app log files are kept.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Role.ClaimType' -Value 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid' -Initialize -Validation 'string' -Description 'Claim type of the customer roles the app creates in PSU. The default, the Windows group SID, fits Windows authentication; an OpenID Connect provider usually needs its groups claim.'

Remove-Variable -Name sqlWizardDataRoot
