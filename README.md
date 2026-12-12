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
