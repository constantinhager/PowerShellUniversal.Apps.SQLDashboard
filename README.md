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
