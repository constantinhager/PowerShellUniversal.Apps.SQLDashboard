---
status: current
last-verified: 2026-12-13
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

WP6 on `ai/wp6-app-pages`, slice 1 done (not merged): exported app commands
`Get-SqlWizardAppCustomer`, `Get-SqlWizardAppDefinition`,
`New-SqlWizardAppCustomer` (user from caller `$User`/`$Roles` via
`Get-SqlWizardCallerContext`), customer admin page `10-Customers.ps1`
(Administrator only), start page with definitions; app migrates the DB at. Build green, 669 tests.

Blocker on LAB PSU (2026-12-15): the app does not start; PSU logs "The module
'PowerShellUniversal.Apps.SQLDashboard' could not be loaded". First PSU load
since PSFramework became a RequiredModule; locally the built module imports.
`lab/Copy-SqlWizardModule.ps1` now imports the module on SQLLabPSU1 in a new
pwsh and prints the exception chain; waiting for that output.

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

Verify slice 1 on LAB PSU (customer page creates roles with caller rights inside a module function; `$Roles` visible). Then WP6 slice 2: wizard 1-6 and 8 on `New-UDStepper` with drafts, then review (step 10), and download (step 11), version admin page, timing test (N3).
