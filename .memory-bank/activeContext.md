---
status: current
last-verified: 2026-12-12
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

Plan Draft 0.5 and spec Draft 0.9: PowerShell 7 only (P11, spec Q35 and A7)
and S1 on the LAB PSU host (P12). LAB scripts written in `lab/`, not run.
WP0 and LAB merged into `main` (fast-forward, 2026-12-12); build on `main`
green as `0.2.0-preview0001`. S1 work runs on `ai/s1-spike`.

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

Spike S1 done (all four tests passed, `docs/plan/spike-s1-result.md`).
Next: remove the spike pages and `Test-SqlWizardSqlite`, merge
`ai/s1-spike` into `main`, then WP1 (data access layer).
