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
orchestrator (plan P13, Confirmed); build green with 587 tests.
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

## Decisions confirmed 2026-12-13

- Setup as SYSTEM in a scheduled task stays (plan P14).
- PSFramework confirmed; modules use minimum versions, Pester pinned (P13).

## Next step

WP5 accepted on LAB (2026-12-13): install, second run with 0 changes, 7/7
 end-state tests, forced restart resumed. Merge `ai/wp5-orchestrator` into
`main` after user approval, then WP6 (PSU app pages). 