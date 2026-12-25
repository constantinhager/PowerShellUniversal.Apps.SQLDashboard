<!-- markdownlint-disable MD033 MD041 -->
<picture>
  <source media="(prefers-color-scheme: dark)"
          srcset="assets/logo-wordmark-dark.png">
  <img align="left" width="300" alt="SQL Dashboard logo"
       src="assets/logo-wordmark-light.png">
</picture>
<!-- markdownlint-enable MD033 -->

**SQL Dashboard** turns SQL Server installs into a guided wizard inside
[PowerShell Universal](https://powershelluniversal.com). Database engineers
answer the wizard per customer; the app produces a reviewed, versioned
install package built on [dbatools](https://dbatools.io) that runs on a
host inside the customer's network.

[![CI](https://github.com/constantinhager/PowerShellUniversal.Apps.SQLDashboard/actions/workflows/ci.yml/badge.svg)](https://github.com/constantinhager/PowerShellUniversal.Apps.SQLDashboard/actions/workflows/ci.yml)
[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/PowerShellUniversal.Apps.SQLDashboard?include_prereleases&label=PowerShell%20Gallery)](https://www.powershellgallery.com/packages/PowerShellUniversal.Apps.SQLDashboard)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<!-- markdownlint-disable MD033 -->
<br clear="left">
<!-- markdownlint-enable MD033 -->

## Why SQL Dashboard

- **No more hand-written install scripts.** The wizard validates every
  answer and fills in sensible defaults: max memory, MAXDOP, and TempDB
  files follow the dbatools rules and are recomputed from each server's
  real hardware at install time.
- **The same input gives the same package.** Every install definition is
  versioned, the review shows what changed since the last version, and a
  content hash identifies each package file for file.
- **Built for service providers.** Each customer's data is isolated behind
  its own PowerShell Universal roles. The PSU server never connects to the
  SQL Servers: the package runs on a run host in the customer's network and
  needs no internet there.
- **Safe to run again.** Every step checks before it changes anything, so a
  second run changes nothing, and an interrupted run resumes where it
  stopped. Pester tests prove the end state of every server.
- **No secrets in packages.** The wizard stores only names of secrets in a
  SecretManagement vault, and every package and every run log is scanned
  for secrets.
- **The customer's files stay with the customer.** SQL Server media and the
  SQL Server Management Studio install files come from shares in the
  customer's network, never through PowerShell Universal.

## Features

This release covers **standalone SQL Server instances**, one or more nodes
per definition.

### Wizard

- Steps for topology and nodes, version and media, features and instance,
  service accounts, storage, network, instance configuration, review, and
  generate. A draft is saved after every step.
- Service accounts: group managed service accounts (the default), domain
  users through a secret reference, or virtual accounts.
- Layered defaults per environment and site, with the source of every
  setting shown in the review.
- Optional lookup of memory, cores, and volumes over CIM, when the PSU
  server can reach the node; otherwise you type them in.
- Network settings with TCP port, firewall rule, TLS certificate, and SPN,
  including a check in Active Directory of which account holds each SPN.
- Optional tooling: Ola Hallengren's Maintenance Solution, sp_WhoIsActive,
  the First Responder Kit, and SQL Server Management Studio 22.
- Clone a definition, or save a new version of it.

### Install package

- A zip with the orchestrator `Install-SqlServer.ps1`, the settings of each
  node, Pester end-state tests, the list of required modules, a manifest
  with the content hash, and a README.
- Before the install: checks of the operating system, free space, pending
  reboots, gMSA retrieval, and the 64 KB allocation unit of the data
  volumes; media copied to each node and verified by hash; power plan.
- The install itself with the cumulative update, then port and firewall,
  TLS certificate, SPN, memory and parallelism settings, error logs, the
  chosen tools, and SSMS.
- Logs as JSON lines per node and per run, and a clear exit code for
  scripts and pipelines.

### Administration

- **Customers:** adding a customer creates its PowerShell Universal roles
  `<Customer>-Reader` and `<Customer>-Author`, each mapped to an Active
  Directory group.
- **SQL Server versions:** the versions the wizard offers, with a warning
  12 months before the end of support.
- **Software:** the tool archives that packages carry, with a column that
  shows when GitHub has a newer version; the required SSMS version, and a
  layout share per customer with a script the customer runs to fill it.
- A daily backup of the app's database, kept for 14 days.

## Requirements

| Where | What |
| --- | --- |
| PowerShell Universal server | PowerShell Universal 5 (tested with 5.6.2) and PowerShell 7.4 or later. The modules [PSFramework](https://www.powershellgallery.com/packages/PSFramework) 1.15.479 or later and, to import step modules into the step library, [PSScriptAnalyzer](https://www.powershellgallery.com/packages/PSScriptAnalyzer) 1.24.0 or later must be installed next to the app; they are not installed automatically. |
| Run host | Windows with PowerShell 7.4 or later, WinRM to every node, an account that is a local administrator on the nodes, read access to the media share, and the modules dbatools 2.9.3 or later, Pester 6.3.0, and PSFramework 1.15.479 or later. The package names any missing module before it starts. |
| SQL Server nodes | Windows Server reachable from the run host over WinRM. |

## Install from the PowerShell Gallery

The module is published as
[PowerShellUniversal.Apps.SQLDashboard](https://www.powershellgallery.com/packages/PowerShellUniversal.Apps.SQLDashboard).
Preview versions are prereleases: include prereleases to find them.

### In the PowerShell Universal admin console

1. Open **Manage > Modules > Discover** and select the **PSGallery** source.
1. Search for `PowerShellUniversal.Apps.SQLDashboard`. For a preview, open
   **Advanced** and select **Include Prerelease**.
1. Select **Install**.
1. Install **PSFramework** the same way, and **PSScriptAnalyzer** if you
   import step modules into the step library.
1. Restart the PowerShell Universal service: PowerShell Universal loads a
   new module only when it starts.

### With PowerShell on the PowerShell Universal server

In an elevated PowerShell 7 session:

```powershell
$modules = 'C:\ProgramData\UniversalAutomation\Repository\Modules'
Save-PSResource -Name PowerShellUniversal.Apps.SQLDashboard -Repository PSGallery -Prerelease -Path $modules
Save-PSResource -Name PSFramework -Repository PSGallery -Path $modules
Save-PSResource -Name PSScriptAnalyzer -Repository PSGallery -Path $modules
Restart-Service -Name PowerShellUniversal
```

Leave out `-Prerelease` once a full release is out. To install from your own
feed (a file share, Azure Artifacts, or Azure Container Registry) or without
a feed, see the
[administration guide](docs/administration-guide.md#install-into-powershell-universal).

## Get started in PowerShell Universal

After the restart, PowerShell Universal loads everything the app needs from
the module and changes nothing else in your instance:

- the app **SQL Server Install Wizard** at `/sql-install-wizard`,
- its own PowerShell 7 environment `SqlInstallWizard`,
- the role `SqlWizard-User`,
- the backup script and its daily schedule.

Then:

1. **Give people access.** Assign the role `SqlWizard-User` to everyone who
   uses the app. Members of the `Administrator` role also see the
   administration pages.
1. **Add your customers.** As an administrator, open **Administration >
   Customers** and add a customer with its reader and author groups. The app
   creates the customer's roles; authors create and change definitions,
   readers only view them.
1. **Prepare the software.** Check **Administration > SQL Server versions**,
   and on **Administration > Software** download the tool archives you want
   to offer. For SSMS, set the required version and the customer's layout
   share, and give the customer the layout script.
1. **Create an install definition.** On **Install definitions**, start a new
   definition for a customer, walk through the wizard, and generate the
   package.
1. **Run the package.** Copy the zip to the run host in the customer's
   network, extract it, and run it in PowerShell 7:

   ```powershell
   .\Install-SqlServer.ps1 -WhatIf   # check first
   .\Install-SqlServer.ps1
   ```

The app keeps its data in `%ProgramData%\SqlInstallWizard` on the
PowerShell Universal server. Upgrading the module leaves the data alone.

## Documentation

- [Administration and development guide](docs/administration-guide.md):
  install from your own feed, the data folder, backup and restore, removal,
  building and testing, releases, and the test lab.

## Roadmap

| Phase | Content | Status |
| --- | --- | --- |
| 1 | Standalone wizard, install package as a download | Done |
| 2 | Custom install steps, policies, handoffs to other teams (for example AD or network), owner team page, verification of their work | Next |
| 3 | High availability: Windows failover clusters, availability groups, failover cluster instances | Planned |
| 4 | Publish packages to Azure DevOps or GitHub as pull requests and deploy them through pipelines | Planned |
| 5 | Ticket system connectors, a relay for customer networks without a line of sight, migration of the app's data to SQL Server | Planned |

## License

[MIT](LICENSE)
