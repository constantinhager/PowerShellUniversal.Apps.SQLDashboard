<!-- markdownlint-disable MD033 MD041 -->
<picture>
  <source media="(prefers-color-scheme: dark)"
          srcset="assets/logo-wordmark-dark.png">
  <img align="left" width="300" alt="SQL Dashboard logo"
       src="assets/logo-wordmark-light.png">
</picture>
<!-- markdownlint-enable MD033 -->

**PowerShellUniversal.Apps.SQLDashboard** is a SQL Server install wizard
for PowerShell Universal. The app collects SQL Server install definitions
and generates install packages that run on a run host in the target
network.

[![CI](https://github.com/constantinhager/PowerShellUniversal.Apps.SQLDashboard/actions/workflows/ci.yml/badge.svg)](https://github.com/constantinhager/PowerShellUniversal.Apps.SQLDashboard/actions/workflows/ci.yml)
[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/PowerShellUniversal.Apps.SQLDashboard?include_prereleases&label=PowerShell%20Gallery)](https://www.powershellgallery.com/packages/PowerShellUniversal.Apps.SQLDashboard)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<!-- markdownlint-disable MD033 -->
<br clear="left">
<!-- markdownlint-enable MD033 -->

## Status

Phase 1 (standalone MVP) passed its acceptance on the lab. See the
[specification](docs/spec/sql-install-wizard-spec.md) and the
[phase 1 plan](docs/plan/phase-1-standalone-mvp-plan.md).

## Install from the PowerShell Gallery

In PowerShell Universal, open **Platform > Modules**, search the PowerShell
Gallery for `PowerShellUniversal.Apps.SQLDashboard`, and install it; or save
it from an elevated session on the PSU host:

```powershell
Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository PSGallery -Path 'C:\ProgramData\UniversalAutomation\Repository\Modules'
```

Add `-Prerelease` for the newest preview. Restart the PowerShell Universal
service afterwards. The other install paths (file share, Azure Artifacts,
ACR) are described under
[Install into PowerShell Universal](#install-into-powershell-universal).

## Releases

GitHub Actions (`.github/workflows/ci.yml`) builds and tests every pull
request and push to `main` on Windows. The version comes from GitVersion:

- A push to `main` publishes a preview, for example `0.2.0-preview0001`, to
  the PowerShell Gallery and as a GitHub prerelease.
- A tag such as `v0.2.0` on `main` publishes the full release to both and
  opens a pull request that moves the `Unreleased` entries of the CHANGELOG
  under the new version.

```powershell
git tag v0.2.0
git push origin v0.2.0
```

The deploy job needs two repository secrets: `GitHubToken`, a personal
access token with Contents and Pull requests write access to this
repository, and `GalleryApiToken`, a PowerShell Gallery API key allowed to
push this module. Without a secret, its publish task is skipped.

## Build and test

Resolve dependencies, build, and test:

```powershell
./build.ps1 -ResolveDependency
```

The built module lands in `output/module/`. It contains the `.universal/`
folder that registers the app in PowerShell Universal.

The module and the app need PowerShell 7. In PowerShell Universal the app
runs in a separate PowerShell 7 environment, not in the integrated one.

## Install into PowerShell Universal

The app is a Universal module: PSU registers the app, its environment, the
role `SqlWizard-User`, the backup script, and its schedule from the module's
`.universal` folder and changes nothing else in the instance.

1. Publish the package to your feed, for example a file share:
   `./build.ps1 -Tasks pack`, then copy
   `output/PowerShellUniversal.Apps.SQLDashboard.<version>.nupkg` into the
   share.
1. On the PSU host, save the module into PSU's module folder from an
   elevated session:

   ```powershell
   Register-PSResourceRepository -Name SqlWizardFeed -Uri '\\server\PSRepo' -Trusted
   Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository SqlWizardFeed -Prerelease -Path 'C:\ProgramData\UniversalAutomation\Repository\Modules'
   ```

   Leave out `-Prerelease` for a release version. PSFramework must be in the
   same folder, at least in the version that `Data/AppDependencies.psd1`
   names; save it the same way from your feed or the PowerShell Gallery.

   To install through **Manage > Modules** instead, see
   [Install through Manage > Modules](#install-through-manage--modules).
1. Restart the PowerShell Universal service; PSU loads a new module only
   when it starts.

Without a feed, copy the built `output/module/PowerShellUniversal.Apps.SQLDashboard/<version>`
folder to `Repository\Modules\PowerShellUniversal.Apps.SQLDashboard\<version>`
and restart PSU; `lab/Copy-SqlWizardModule.ps1` does that on the lab.

### Install from Azure Container Registry

PSResourceGet 1.1.1 or later reads modules from ACR. Publish with an
account that has `AcrPush`, and install with one that has `AcrPull`:

```powershell
Register-PSResourceRepository -Name SqlWizardAcr -Uri 'https://<registry>.azurecr.io' -Trusted
Publish-PSResource -NupkgPath .\output\PowerShellUniversal.Apps.SQLDashboard.<version>.nupkg -Repository SqlWizardAcr
Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository SqlWizardAcr -Prerelease -Path 'C:\ProgramData\UniversalAutomation\Repository\Modules'
```

Without other settings PSResourceGet signs in through the Azure CLI or Az
PowerShell session of the current user. ACR accepts only a token of the
registry's own tenant: if Az PowerShell is signed in to another tenant, use
the Azure CLI (`az login`) or pass the token explicitly. To pass it, store an
Azure access token for `https://management.azure.com` as a secret in a
SecretManagement vault, named after the tenant ID, and register the
repository with `-CredentialInfo`
`([Microsoft.PowerShell.PSResourceGet.UtilClasses.PSCredentialInfo]::new('<vault>', '<tenant ID>'))`.
The token expires after about an hour.

### Install from Azure Artifacts

Use the NuGet v3 URL of the feed and a PAT with the scope **Packaging: read,
write & manage**, as a PSCredential with any user name:

```powershell
$feedUri = 'https://pkgs.dev.azure.com/<organization>/<project>/_packaging/<feed>/nuget/v3/index.json'
$credential = Get-Credential -UserName 'pat' -Message 'Azure Artifacts PAT as password'
Register-PSResourceRepository -Name SqlWizardArtifacts -Uri $feedUri -Trusted
Publish-PSResource -NupkgPath .\output\PowerShellUniversal.Apps.SQLDashboard.<version>.nupkg -Repository SqlWizardArtifacts -Credential $credential -ApiKey 'AzureArtifacts'
Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository SqlWizardArtifacts -Credential $credential -Prerelease -Path 'C:\ProgramData\UniversalAutomation\Repository\Modules'
```

Pass `-Credential` on every call. PSResourceGet does not support the Azure
Artifacts Credential Provider, but version 1.2.1 still asks for it on a
`pkgs.dev.azure.com` URL when the repository only names the PAT through
`-CredentialInfo`. Azure Artifacts ignores the API key; NuGet needs one.

### Install through Manage > Modules

**Manage > Modules > Sources** lists the PSResourceGet repositories of the
account PSU runs as, and its form takes only a name and a URL. To use a file
share there:

1. Register the share for the PSU service account. PSU runs as LocalSystem by
   default, so run the registration as SYSTEM, for example as a one-time
   scheduled task:

   ```powershell
   $command = "Register-PSResourceRepository -Name SqlWizardFeed -Uri '\\server\PSRepo' -Trusted"
   $action = New-ScheduledTaskAction -Execute 'C:\Program Files\PowerShell\7\pwsh.exe' -Argument "-NoProfile -Command `"$command`""
   Register-ScheduledTask -TaskName 'RegisterSqlWizardFeed' -Action $action -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
   Start-ScheduledTask -TaskName 'RegisterSqlWizardFeed'
   Start-Sleep -Seconds 15
   Unregister-ScheduledTask -TaskName 'RegisterSqlWizardFeed' -Confirm:$false
   ```

1. Give the service account read access to the share and its folder. A share
   on another server sees the PSU host's computer account. A share on the
   PSU host itself sees `NT AUTHORITY\SYSTEM`, so grant SYSTEM read there.
1. On **Discover**, select the source and search for the full name
   `PowerShellUniversal.Apps.SQLDashboard` or for `*SQLDashboard*`, with
   prerelease versions included for a prerelease build. A bare part of the
   name such as `SQLDashboard` fails with "Could not parse version" on a file
   share: PSResourceGet (1.1.1 in PSU, also 1.2.1) reads the rest of the file
   name as the version.
1. Restart the PowerShell Universal service after the install.

### Data folder

The app keeps its data in `%ProgramData%\SqlInstallWizard`: the database
`wizard.db` and the folders `packages`, `backups`, and `logs`. At every start
the app restricts these folders to the PSU service account, administrators,
and SYSTEM. Upgrading the module leaves the data alone; the app migrates the
database at its next start.

## Backup and restore

The PSU schedule **SQL Install Wizard database backup** runs
`Backup-SqlWizardDatabase` daily at 02:00. It writes
`backups\wizard-<yyyyMMdd-HHmmss>.db` and deletes backups older than 14 days.
Change the folder or the retention with the settings
`SqlInstallWizard.Backup.Path` and `SqlInstallWizard.Backup.RetentionDays`
(`Set-PSFConfig` and `Register-PSFConfig -Scope SystemDefault`).

To restore: stop the PowerShell Universal service, delete `wizard.db-wal`
and `wizard.db-shm`, copy the backup over `wizard.db`, and start the service.

## Remove

Stop the PowerShell Universal service, delete
`Repository\Modules\PowerShellUniversal.Apps.SQLDashboard`, and start the
service. PSU no longer loads the resources of the module's `.universal`
folder: the app, its environment, the role `SqlWizard-User`, and the backup
script and schedule. Nothing else changes. Two things stay on
purpose, because an administrator created them:

- The customer roles the app created, such as `Contoso-Reader` and
  `Contoso-Author`. The Customers page lists them; delete them under
  **Security > Roles** or with `Remove-PSURole`.
- The data folder `%ProgramData%\SqlInstallWizard`. Delete it when the data
  is no longer needed.

## Lab

The [lab](lab/) folder holds the AutomatedLab scripts for the test lab on
Hyper-V: a domain controller, a PowerShell Universal host, a run host, and
two SQL nodes. Put the PowerShell 7 and PowerShell Universal MSI files in
`<LabSources>\SoftwarePackages`, then run in an elevated session:

```powershell
$password = Read-Host -Prompt 'Lab password' -AsSecureString
.\lab\Deploy-SqlWizardLab.ps1 -AdminPassword $password -PowerShellMsiName '<PowerShell MSI>' -UniversalMsiName '<PSU MSI>'
.\lab\Copy-SqlWizardModule.ps1
```

`.\lab\Deploy-SqlWizardLab.ps1 -Remove` tears the lab down. Running the
deploy script again on an existing lab, without `-AdminPassword`, repeats only
the post-deployment steps; each skips work that is already done.

The lab network uses NAT, so the lab machines reach the internet through the
Hyper-V host. The lab PSU instance runs with the free Devolutions developer
license, which allows non-production use only. To install it:

1. Open a console on the PSU host with `Connect-LabVM -ComputerName SQLLabPSU1`.
1. In a browser on that host, open `http://localhost:5000`.
1. In the first-run wizard, select **Login with Devolutions Account** and
   sign in. PSU installs the developer license.

The sign-in returns to a `localhost` port on the PSU host, so it works only
from a browser on that host, not from the Hyper-V host.
