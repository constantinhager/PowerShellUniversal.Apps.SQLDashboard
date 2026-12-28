# PSFramework is imported here, not through RequiredModules. Its assembly has
# method signatures with System.Data.SqlClient types; PowerShell 7 ships that
# assembly, but the PowerShell 7 host of PSU does not, so PSFramework's import
# fails there. RequiredModules load before any module code runs, so the module
# loads its own copy first when the host has none.
try {
    $null = [System.Reflection.Assembly]::Load('System.Data.SqlClient')
}
catch {
    $null = [System.Reflection.Assembly]::LoadFrom((Join-Path -Path $PSScriptRoot -ChildPath 'lib\System.Data.SqlClient.dll'))
}
$sqlWizardAppDependencies = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath 'Data\AppDependencies.psd1')
Import-Module -Name 'PSFramework' -MinimumVersion $sqlWizardAppDependencies.PSFramework.MinimumVersion -Global -ErrorAction Stop
Remove-Variable -Name sqlWizardAppDependencies

# Configuration of the app, read with Get-PSFConfigValue. An administrator
# overrides a value for the PSU service with Set-PSFConfig and
# Register-PSFConfig -Scope SystemDefault; -Initialize keeps such values.
$sqlWizardDataRoot = Join-Path -Path ([System.Environment]::GetFolderPath('CommonApplicationData')) -ChildPath 'SqlInstallWizard'

Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Database.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'wizard.db') -Initialize -Validation 'string' -Description 'Path of the SQLite database of the wizard.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Package.OutputPath' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'packages') -Initialize -Validation 'string' -Description 'Folder that receives the generated install packages.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Inventory.StaleDays' -Value 30 -Initialize -Validation 'integerpositive' -Description 'Days after which a node''s newest inventory counts as not refreshed and needs attention (plan P58).'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'ToolArchive.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'tools') -Initialize -Validation 'string' -Description 'Folder with the archives of the optional tools that packages carry, kept on the Software admin page.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Step.CachePath' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'steps') -Initialize -Validation 'string' -Description 'Folder of the step cache: one folder per imported step module version, <Module>\<Version>, never changed once written (plan P19).'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Ssms.ChannelUri' -Value 'https://aka.ms/ssms/22/release/channel' -Initialize -Validation 'string' -Description 'Release channel manifest of SSMS 22; the Software admin page reads the current SSMS version from it.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Logging.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'logs') -Initialize -Validation 'string' -Description 'Folder of the app log files, written as JSON lines by the PSFramework logfile provider.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Logging.RetentionDays' -Value 90 -Initialize -Validation 'integerpositive' -Description 'Number of days the app log files are kept.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Backup.Path' -Value (Join-Path -Path $sqlWizardDataRoot -ChildPath 'backups') -Initialize -Validation 'string' -Description 'Folder of the daily database backups made with VACUUM INTO.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Backup.RetentionDays' -Value 14 -Initialize -Validation 'integerpositive' -Description 'Number of days the database backups are kept; a failed backup deletes none.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'Role.ClaimType' -Value 'http://schemas.microsoft.com/ws/2008/06/identity/claims/groupsid' -Initialize -Validation 'string' -Description 'Claim type of the customer roles the app creates in PSU. The default, the Windows group SID, fits Windows authentication; an OpenID Connect provider usually needs its groups claim.'
Set-PSFConfig -Module 'SqlInstallWizard' -Name 'SigningKey.Vault' -Value 'Database' -Initialize -Validation 'string' -Description 'PSU secret vault that keeps the signing keys of the manual verification channel (phase 2 WP16).'

Remove-Variable -Name sqlWizardDataRoot
