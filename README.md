# PowerShellUniversal.Apps.SQLDashboard

SQL Server install wizard for PowerShell Universal. The app collects SQL
Server install definitions and generates install packages that run on a run
host in the target network.

## Status

Phase 1 (standalone MVP) is in progress. See the
[specification](docs/spec/sql-install-wizard-spec.md) and the
[phase 1 plan](docs/plan/phase-1-standalone-mvp-plan.md).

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
1. On the PSU host, register the feed once and save the module into PSU's
   module folder (or install it through **Manage > Modules**):

   ```powershell
   Register-PSResourceRepository -Name SqlWizardFeed -Uri '\\server\PSRepo' -Trusted
   Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository SqlWizardFeed -Path 'C:\ProgramData\UniversalAutomation\Repository\Modules'
   ```

   PSFramework must be in the same folder, at least in the version that
   `Data/AppDependencies.psd1` names; save it the same way from your feed
   or the PowerShell Gallery.
1. Restart the PowerShell Universal service; PSU loads a new module only
   when it starts.

Without a feed, copy the built `output/module/PowerShellUniversal.Apps.SQLDashboard/<version>`
folder to `Repository\Modules\PowerShellUniversal.Apps.SQLDashboard\<version>`
and restart PSU; `lab/Copy-SqlWizardModule.ps1` does that on the lab.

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
