---
status: current
last-verified: 2026-12-13
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

WP3 merged into `main`. WP4 done on `ai/wp4-generator` (not merged):
`New-SqlWizardPackage` with `ConvertTo-SqlWizardPsd1`,
`Write-SqlWizardPackageFile`, `Get-SqlWizardContentHash`,
`Find-SqlWizardSecret`, `Test-SqlWizardPackageSyntax`; module pins in
`source/Data/PackageDependencies.psd1`; golden package in
`tests/Golden/Standalone`. Build green, 492 tests.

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

Merge WP4 into `main`, then WP5 (orchestrator and built-in steps in
`source/PackageTemplate`, tested on LAB). The orchestrator reads
`Definition.psd1`, `Nodes/*.psd1`, and `RequiredModules.psd1` only with
`Import-PowerShellDataFile`.
Open: no admin functions yet to create environment and site profiles or edit
the baseline; tests insert them with SQL.
