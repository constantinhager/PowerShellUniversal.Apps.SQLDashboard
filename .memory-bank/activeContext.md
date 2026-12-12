---
status: current
last-verified: 2026-12-12
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

WP0 done on branch `ai/wp0-scaffold`: Sampler `SimpleModule` scaffold,
`New-UDSQLDashboardApp`, start page, `.universal/dashboards.ps1` and
`roles.ps1`, `CopyPaths` for all five folders, QA test for the app files.
Build and test are green with GitVersion (`main` exists).

## Evidence

- `docs/plan/phase-1-standalone-mvp-plan.md`: decisions P1 to P10, work
  packages S1, LAB, WP0 to WP8.
- `build.yaml`, `source/`, `tests/QA/universal.tests.ps1`.
- Last build: 26 tests passed, 0 skipped.

## Open points

- On `ai/*` branches GitVersion falls back to default config: version
  `0.2.0`, prerelease tag truncated to `ai`. Add an `ai` branch rule to
  `GitVersion.yml` if distinct prerelease tags matter.
- `.universal/dashboards.ps1` uses `Environment = 'Integrated'` until S1.
- Deploy stage in `azure-pipelines.yml` still fences on `MyOrgName`.

## Next step

Spike S1 (SQLite in every PSU environment, `New-UDStepper`, `New-PSURole`
from an app, `.universal/` surviving both packaging paths), LAB in parallel.
A local PSU install exists: `C:\Program Files (x86)\Universal\Modules` is on
`PSModulePath`.
