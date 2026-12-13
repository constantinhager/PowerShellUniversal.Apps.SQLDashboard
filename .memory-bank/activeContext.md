---
status: current
last-verified: 2026-12-13
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

WP4 on `main`. WP5 on `ai/wp5-orchestrator` (not merged): package template
in `source/PackageTemplate` with `Install-SqlServer.ps1`, the orchestrator
module `Modules/SqlInstall`, 13 built-in steps under `Steps/`, and
`Tests/SqlServer.Tests.ps1`. Unit part done, build green with 577 tests. LAB
part open: `lab/Initialize-SqlWizardRunTest.ps1` prepares the lab (gMSA,
SQL-Admins, SQL 2022 media, pinned modules on SQLLabRUN1, package in
C:\Packages); the user runs it, then the orchestrator on SQLLabRUN1.
PSFramework 1.15.479 now does logging and configuration in app and
orchestrator (plan P13, Proposed); build green with 587 tests.
## Evidence

- `docs/plan/phase-1-standalone-mvp-plan.md`: P1 to P12, S1 now depends on
  LAB.
- `lab/Deploy-SqlWizardLab.ps1` (deploy, `-Remove` tears down) and
  `lab/Copy-SqlWizardModule.ps1` (copies the built module to SQLLabPSU1).
  Machine names use the fixed prefix `SQLLab`; no other labs are imported.
- Manifest: `PowerShellVersion = '7.4'`, `CompatiblePSEditions = 'Core'`;
  pipeline matrix without Windows PowerShell 5.1.

## Open points

- App environment is now the module's own `SqlInstallWizard` (PowerShell 7
  type); confirm its separate host process on LAB. The copied module's
  app and the `SqlWizard-User` role load after a PSU service restart; the
  copy script now restarts PSU.
- LAB network uses NAT; verified 2026-12-12: VMs reach the internet once
  `Install-Lab` finishes (DC DNS forwarders are set after the root DC). Lab PSU uses the
  Devolutions developer license, requested in the first-run wizard on
  SQLLabPSU1 (localhost callback).
- On `ai/*` branches GitVersion uses default config: version `0.2.0`,
  prerelease tag truncated to `ai`.
- Deploy stage in `azure-pipelines.yml` still fences on `MyOrgName`.

## Assumption for expert review

- SQL setup runs as SYSTEM in a scheduled task (option A) instead of
  Install-DbaInstance with CredSSP (option B). Chosen by the agent because the
  user was unavailable; keeps CredSSP off and delegates no credentials.
  Domain-user and sa passwords sit in an ACL'd configuration file on the node
  during setup.

## Next step

User runs `lab/Initialize-SqlWizardRunTest.ps1`, then on SQLLabRUN1:
`-WhatIf`, install, second run (expect 0 changed), forced-reboot run. Fix
what the LAB run finds; known risks: SQL setup validating the gMSA inside a
WinRM session, dbatools output property names (`Get-DbaSpConfigure.Name`,
`Test-DbaMaxDop.RecommendedMaxDop`), and optional tools needing internet.
Then merge WP5 and start WP6 (PSU app pages).
Open: no admin functions yet to create environment and site profiles or edit
the baseline; tests insert them with SQL.