---
status: current
last-verified: 2026-12-12
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

WP2 done on `ai/wp2-domain-validation` (not merged): `Test-SqlWizardValue`,
`Test-SqlWizardTopology`, `Test-SqlWizardDefinition` (per step or whole),
`Get-SqlWizardSqlVersion`; saving a version validates first. Answer keys are
listed in the plan section Definition answers. Build green, 334 tests.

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

## Next step

Merge WP2 into `main`, then WP3 (merge of baseline, environment, site,
definition, and node layers; computed defaults for max memory, MAXDOP, TempDB).
