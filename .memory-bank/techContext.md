---
status: current
last-verified: 2026-12-12
owner: active-agent
source: docs/spec/sql-install-wizard-spec.md
---

# Tech context

## Stack

- Planned: current PowerShell Universal release (licensed), app shipped as a
  Universal module (`.universal` folder), PowerShell core module, dbatools,
  FailoverClusters module, Pester, PSScriptAnalyzer, SQLite (later SQL
  Server).
- Sampler 0.120.1 `SimpleModule` scaffold; `RequiredModules.psd1` adds
  `Sampler.GitHubTasks`. GitVersion 5.12 is installed locally.
- Runtime: PowerShell 7.4+ Core only (P11). Lab: AutomatedLab 5.61 on
  Hyper-V, scripts in `lab/`.
- PSFramework 1.15.479 (pinned in the module manifest, `RequiredModules.psd1`,
  `Data/PackageDependencies.psd1`, and `SqlInstall.psd1`) for logging and
  configuration (P13). Run packages pin dbatools 2.9.3, Pester 6.3.0, and
  PSFramework 1.15.479.

## Environment

- Windows. Git repository initialized locally; no remote yet.
  `promptHistory.md` and `.memory-bank/session/` are git-ignored.

## Constraints

- Generated packages contain no secrets; pipelines resolve secret names.
- Install media and modules come from internal shares (offline install).
- The target PSU instance holds other content: no Git sync, no PSU
  Deployments. It is a single node with a SQL Server or Azure SQL backend.
- Module feed: file share or Azure Artifacts (ACR also works with
  PSResourceGet 1.1.1 or later), or a Git checkout copied into
  `Repository\Modules\<name>\<version>` on the PSU host.
- App data: SQLite on the PSU host first; SQL Server later via migration.
- Only SQL Server versions within Microsoft extended support.
- Single AD domain. FCI storage: S2D first (Windows Server Datacenter), iSCSI
  later. The SQL team may lack AD rights: use handoff mode.
- MSP scenario: the PSU host may have no connectivity to target
  environments; checks run inside them and only signed results reach PSU.

## Validation

- `npx -y markdownlint-cli2 "docs/spec/*.md"` with `.markdownlint.jsonc`.
- Mermaid blocks rendered with `@mermaid-js/mermaid-cli` and local Edge.
- Build and test (detached, see execution-safety rules):
  `./build.ps1 -ResolveDependency`. GitVersion needs the local `main`
  branch.
- PSU runs the `PowerShell 7` environment in its own host
  (`Universal\Hosts\7.5\PowerShellUniversal.Host.exe`, PS 7.6.10, .NET 10 on
  PSU 2027.1.1), not the installed `pwsh.exe`.
