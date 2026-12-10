# Phase 1 plan: standalone MVP

This plan breaks phase 1 of the
[SQL Install Wizard specification](../spec/sql-install-wizard-spec.md) into
ordered work packages with exit criteria. It is written for the engineers who
build phase 1 and the reviewer who accepts it. The specification stays the
source of truth; this plan only decides order, scope cuts, and how each part
is proven.

| Field | Value |
| --- | --- |
| Status | Draft 0.2 |
| Date | 2026-12-10 |
| Specification | Draft 0.6 |
| Phase | 1, standalone MVP |

## Contents

1. [Scope](#scope)
1. [Plan decisions](#plan-decisions)
1. [Repository layout](#repository-layout)
1. [Work packages](#work-packages)
1. [Data schema for phase 1](#data-schema-for-phase-1)
1. [Built-in steps for standalone](#built-in-steps-for-standalone)
1. [Deterministic package rules](#deterministic-package-rules)
1. [Test strategy](#test-strategy)
1. [Phase 1 acceptance](#phase-1-acceptance)
1. [Risks](#risks)

## Scope

Phase 1 delivers the specification's first delivery phase: a standalone
wizard including virtual accounts, SQLite storage, built-in steps, and a
downloadable zip package.

### In scope

- Wizard steps 1 to 6, 8, 10, and 11 for the `Standalone` topology, one or
  more independent nodes per definition.
- Service accounts: gMSA (default), domain user by secret reference, and
  virtual accounts.
- Layered defaults: baseline, environment, site, definition, node, with
  computed defaults such as max memory (rule W1).
- Data-driven SQL version list with the 12-month warning.
- Definition versioning (W4), cloning (W3), and drafts saved after every
  step.
- Package generator: orchestrator, per-node `.psd1`, Pester end-state tests,
  `RequiredModules.psd1`, `manifest.json`, `README.md`, zip download.
- Secret scan and PSScriptAnalyzer over every generated package.
- Per-customer role scoping in the data model and on every page.
- Delivery as a Universal module from a file share, Azure Artifacts, or ACR.
- SQLite file outside the module folder and a daily `VACUUM INTO` backup.

### Out of scope

| Item | Phase |
| --- | --- |
| Policies: lock, range, required, forbidden | 2 |
| Step 9 and custom step modules; step import page | 2 |
| Handoff mode, prerequisite requests, owner team page | 2 |
| Direct and manual verification channels | 2 |
| Step 7, WSFC, FCI, AG | 3 |
| Publish, pipelines, pipeline verification channel | 4 |
| Ticket connectors, relay, SQL Server migration, iSCSI | 5 |

In phase 1, a gMSA must already exist. The `PreInstall` gMSA test stops the
run before setup when it does not.

## Plan decisions

These decisions are not in the specification. P1 to P6 were confirmed on
2026-12-10; P7 follows from P1 and is open for review.

| # | Decision | Why | Status |
| --- | --- | --- | --- |
| P1 | Scaffold the module with the `PowerShellUniversalApp` template of [PowerShellUniversal.Plaster](https://github.com/steviecoaster/PowerShellUniversal.Plaster); the `.universal` folder ships inside the module | PSU app layout and registration from a maintained template | Confirmed |
| P2 | Policies wait for phase 2; phase 1 merges layers and computes defaults only | Matches the delivery phases; the merge engine keeps a hook for policies | Confirmed |
| P3 | A customer table and a `CustomerId` on profiles and definitions exist from the first schema version | Adding tenancy later means migrating every row | Confirmed |
| P4 | When the package runs by hand, secret references resolve through `Microsoft.PowerShell.SecretManagement` on the run host | Phase 1 has no pipeline to map secret names | Confirmed |
| P5 | SQLite access through `Microsoft.Data.Sqlite` loaded by the module; spike S1 confirms it loads inside the PSU process | One library on Windows PowerShell and PowerShell 7 | Confirmed |
| P6 | Generated data files are rendered by a deterministic `.psd1` serializer; the orchestrator, steps, and tests are static files | Rule A2 without a template engine dependency | Confirmed |
| P7 | Sampler wraps the scaffolded module for build, tests, versioning, and packaging; CI uses Sampler's Azure Pipelines template | The template ships no build, tests, or CI (see [Scaffolding](#scaffolding)) | For review |

### Scaffolding

The template was run on 2026-12-10 with PowerShellUniversal.Plaster 1.2.0
and Plaster 2.1.5. Findings:

- It generates only runtime files: manifest, a dot-sourcing `.psm1`,
  `public/`, `private/`, `dashboards/App.ps1` with `pages/`, and
  `.universal/dashboards.ps1`, which registers the app with `New-PSUApp`,
  `Module`, `Command`, `AutoDeploy`, and `Environment`.
- It ships no build script, tests, versioning, or CI, which is why P7 adds
  Sampler around it.
- `New-PSUAppModule` in version 1.2.0 fails: the manifest reads
  `.universal\dashboards.ps1`, but the published template folder is named
  `universal`. Workaround: copy the template, rename the folder to
  `.universal`, and call `Invoke-Plaster` on the copy. The scaffold then
  imports and exports `New-UDSQLDashboardApp`.
- `New-PSUAppModule` prompts for `-Version` when it is omitted; pass every
  parameter in non-interactive runs.
- `private\.gitkeep` is created as a folder, not a file; delete it.

The scaffold command for WP0, run against the corrected template copy:

```powershell
$plasterParameters = @{
    TemplatePath    = $correctedTemplatePath
    DestinationPath = $scaffoldPath
    ModuleName      = 'PowerShellUniversal.Apps.SQLDashboard'
    AppName         = 'SQLDashboard'
    Description     = 'SQL Server install wizard for PowerShell Universal'
    Author          = 'Constantin Hager'
    Version         = '0.1.0'
    Authentication  = 'Yes'
    Environment     = 'PowerShell 7'
    IncludePages    = 'Yes'
}
Invoke-Plaster @plasterParameters
```

The content of the generated module folder becomes `source/`. Sampler then
changes three things: the `.psm1` is emptied because ModuleBuilder merges
`public/` and `private/` into it, GitVersion replaces the fixed version, and
`build.yaml` copies `dashboards/` and `.universal/` into the built module.
The template's `Role = @('Administrator')` in `.universal/dashboards.ps1` is
replaced by the per-customer roles in WP6.

## Repository layout

```text
PowerShellUniversal.Apps.SQLDashboard/
  build.ps1, build.yaml, RequiredModules.psd1, Resolve-Dependency.*
  GitVersion.yml, azure-pipelines.yml, CHANGELOG.md, README.md
  source/                    # generated by the PSU app template (P1)
    PowerShellUniversal.Apps.SQLDashboard.psd1
    PowerShellUniversal.Apps.SQLDashboard.psm1   # emptied for ModuleBuilder
    public/                  # New-UDSQLDashboardApp and functions admins call
    private/                 # data access, merge, serializer, validators
    dashboards/
      App.ps1                # New-UDApp with the pages
      pages/                 # start page, wizard, admin pages
    .universal/
      dashboards.ps1         # New-PSUApp registration from the template
      schedules.ps1          # daily SQLite backup, added in WP7
    Data/
      Migrations/            # 0001-initial.sql, 0002-...
      Seed/                  # baseline profile, SQL lifecycle
    PackageTemplate/         # static orchestrator, built-in steps, tests
  tests/
    QA/                      # manifest, help, PSScriptAnalyzer
    Unit/                    # one file per public and private function
    Integration/             # generate and run on a lab host
  docs/
    spec/
    plan/
```

Folder names `public`, `private`, and `dashboards` keep the template's
lowercase spelling; ModuleBuilder matches its source folders without regard
to case.

## Work packages

```mermaid
flowchart LR
    s1["S1 Spike<br/>SQLite in PSU,<br/>stepper limits"]
    wp0["WP0 Scaffold<br/>PSU template, Sampler, QA"]
    wp1["WP1 Data access<br/>migrations, SQLite"]
    wp2["WP2 Domain and<br/>validation"]
    wp3["WP3 Merge engine<br/>layers, computed defaults"]
    wp4["WP4 Generator<br/>serializer, zip, scans"]
    wp5["WP5 Orchestrator and<br/>built-in steps"]
    wp6["WP6 PSU app<br/>wizard, list, admin"]
    wp7["WP7 Delivery<br/>feed, coexistence, backup"]
    wp8["WP8 Acceptance<br/>lab install"]

    s1 --> wp1
    s1 --> wp6
    wp0 --> wp1 --> wp2 --> wp3 --> wp4
    wp0 --> wp5 --> wp4
    wp3 --> wp6
    wp4 --> wp6
    wp6 --> wp7 --> wp8
    wp4 --> wp8
```

WP5 does not depend on the database, so a second engineer can build it in
parallel with WP1 to WP3.

| WP | Content | Size | Exit criterion |
| --- | --- | --- | --- |
| S1 | Load the SQLite library inside the PSU process; build a three-step `New-UDStepper` with `-OnValidateStep`, draft save, and jump back; publish the scaffold to a file share feed and check that `.universal/` survives `Publish-PSResource` and `Install-PSResource` | S | Written spike result confirms or replaces P5, lists stepper limits, and proves `.universal/` survives packaging |
| WP0 | Scaffold `source/` with the corrected PSU app template (P1); add Sampler build files, `GitVersion.yml`, QA tests, and `azure-pipelines.yml` (P7); `build.yaml` copies `dashboards/` and `.universal/` | S | `./build.ps1 -ResolveDependency -Tasks test` is green; the built module imports and exports `New-UDSQLDashboardApp` |
| WP1 | Data access layer: connection per call, parameterized queries only, versioned migrations, schema version table, seed data | M | Unit tests create, migrate, and reopen a database; a second migration run changes nothing |
| WP2 | Definition schema, input validation by type and pattern, standalone topology validator, SQL lifecycle filter, versioning and clone | M | Invalid names, paths, ports, and accounts are rejected; virtual accounts refused for non-standalone topologies |
| WP3 | Merge of five layers into an effective configuration per node; computed defaults for max memory, MAXDOP, and TempDB files; layer of origin recorded per value | M | Table-driven tests cover every layer winning and every computed default |
| WP4 | Deterministic `.psd1` serializer, package assembly, `manifest.json` with hashes, deterministic zip, secret scan, parse and PSScriptAnalyzer gate | L | Same definition version produces the same zip hash twice; a planted secret blocks generation |
| WP5 | `Install-SqlServer.ps1` orchestrator, built-in steps with Test and Set, `-WhatIf`, reboot checkpoint, JSON log, Pester end-state tests | L | Orchestrator unit tests with mocked dbatools; second run reports no change |
| WP6 | Start page, wizard steps 1 to 6, 8, 10, 11, version admin page, roles per customer, download | L | Every step validates in under 2 seconds (N3); a Reader cannot save |
| WP7 | Universal module packaging, install from file share, Azure Artifacts, and ACR; database path under `%ProgramData%`; daily backup schedule; file ACL | M | Install and removal leave all other PSU resources unchanged (N8) |
| WP8 | Lab: domain controller, PSU host, two SQL hosts; install a gMSA definition and a virtual-account definition from downloaded packages | M | Phase 1 acceptance criteria pass |

Sizes are relative: S is up to a few days, M about a week, L about two
weeks for one engineer.

## Data schema for phase 1

The first migration creates only the tables phase 1 uses, in the shape of
the specification's data model, so later phases add tables rather than
change them.

| Table | Purpose | Notes |
| --- | --- | --- |
| `SchemaVersion` | Applied migrations | One row per migration, with hash |
| `Customer` | Tenancy boundary | Name, PSU role prefix (P3) |
| `EnvironmentProfile` | Dev, Test, Prod defaults | `CustomerId`; JSON settings |
| `SiteProfile` | Site and domain defaults | Refines one environment profile |
| `SqlVersion` | Lifecycle data | Version, extended end date, dbatools support |
| `InstallDefinition` | Identity and owner | `CustomerId`, name, owner |
| `DefinitionVersion` | Immutable saved answers | Version, topology, JSON answers, created by and at, draft flag |
| `Node` | Nodes of a version | Computer name, order, JSON overrides |
| `StepVersion` | Built-in steps for now | Name, version, phase, hash |
| `StepSelection` | Steps a version uses | Pins step version and hash |
| `Package` | Generated packages | Hash, generator version, file path, created by and at |

Rules for the data access layer:

- Every query is parameterized; no SQL is built from wizard input.
- Every read filters by the customers the caller's roles allow; the filter
  lives in the data access layer, not in the pages.
- Saving never updates a `DefinitionVersion`; it inserts a new one (W4).
  Drafts are the one exception and are replaced until saved.

## Built-in steps for standalone

| Phase | Step | Backing command |
| --- | --- | --- |
| `PreInstall` | Test operating system, free space, pending reboot | CIM and registry queries |
| `PreInstall` | Test gMSA retrieval (gMSA only) | `Test-ADServiceAccount` |
| `PreInstall` | Set power plan | `Set-DbaPowerPlan` |
| `Install` | Install instance with CU | `Install-DbaInstance` |
| `PostInstall` | Port and firewall | `Set-DbaTcpPort`, `New-DbaFirewallRule` |
| `PostInstall` | TLS certificate | `Set-DbaNetworkCertificate` |
| `PostInstall` | SPN (domain accounts only) | `Set-DbaSpn` |
| `PostInstall` | Memory, MAXDOP, cost threshold | `Set-DbaMaxMemory`, `Set-DbaMaxDop`, `Set-DbaSpConfigure` |
| `PostInstall` | TempDB and error logs | `Set-DbaTempDbConfig`, `Set-DbaErrorLogConfig` |
| `PostInstall` | Optional tools | `Install-DbaMaintenanceSolution`, `Install-DbaWhoIsActive`, `Install-DbaFirstResponderKit` |
| `Validate` | End-state Pester tests | `SqlServer.Tests.ps1` |

Every step has a Test and a Set function. Set runs only when Test returns
`$false`, which proves rule N2.

## Deterministic package rules

Rule N1 needs byte-identical output. The generator follows these rules:

- Hashtable keys are written in ordinal sort order; arrays keep their
  defined order.
- Numbers and dates use the invariant culture; dates are ISO 8601 UTC.
- Text files use UTF-8 without BOM and CRLF line endings.
- The zip is built with `System.IO.Compression`, entries in ordinal path
  order, a fixed timestamp, and a fixed compression level.
  `Compress-Archive` is not used because it records file times.
- `manifest.json` contains no generation time. Who and when are stored in the
  `Package` table, not in the package.
- The manifest hash covers every file except `manifest.json` itself.

## Test strategy

| Level | What | Where |
| --- | --- | --- |
| QA | Manifest, exports, comment-based help, PSScriptAnalyzer | `tests/QA`, every build |
| Unit | Data access on a temporary database, validators, merge, serializer, generator, orchestrator with mocked dbatools | `tests/Unit`, every build |
| Golden files | A fixed definition generates a package that is compared with a committed expected package | `tests/Unit`, every build |
| Integration | Generate, copy to a lab host, run, run again, run Pester end-state tests | `tests/Integration`, lab only |
| UI | Manual walkthrough with the wireframes as reference; timed step validation | WP6 and WP8 |

Coverage is at least 80 % for merge, validator, and generator (N6). The lab
is built with AutomatedLab on Hyper-V and torn down after the run.

## Phase 1 acceptance

Phase 1 is accepted when the specification's criteria below pass in the lab:

| Spec criterion | Proof |
| --- | --- |
| 1: Dev standalone default instance with a gMSA installs without manual edits | WP8 run log |
| 2: virtual accounts need no AD object and are not offered for FCI or AG | WP8 run log; WP2 unit test |
| 3: second run leaves the nodes unchanged | WP8 second run reports no change |
| 5: only supported SQL versions appear in step 2 | WP2 unit test with a fixed date |
| 7: installing the app leaves other PSU resources unchanged | WP7 before and after export |
| 8: no generated file contains a secret | WP4 secret scan test |
| 11: the app installs from Azure Artifacts, a file share, and ACR | WP7 install log per feed |
| 17: one customer's members see nothing of another customer | WP1 unit test; WP6 manual check |

## Risks

| Risk | Effect | Mitigation |
| --- | --- | --- |
| SQLite native library fails to load in the PSU process | WP1 blocked | Spike S1 first; fall back to another library behind the same data access layer |
| NuGet packaging drops the `.universal/` dot folder, as the template module itself appears to show | PSU installs the module but never registers the app | Spike S1 publishes and reinstalls the scaffold; a QA test asserts `.universal/dashboards.ps1` is in the built module and the `.nupkg` |
| The template's `New-PSUAppModule` stays broken in later releases | Rescaffolding fails | Scaffold once from the corrected copy; the template is not a build dependency |
| `New-UDStepper` cannot jump back or save per step as specified | Wizard rules W3 and W4 only partly met | Spike S1; fall back to one page per step with a shared draft |
| dbatools changes `Install-DbaInstance` parameters | Generated packages break | Pin dbatools in `RequiredModules.psd1`; golden-file tests catch drift |
| CredSSP needed for remote install from a share | Install fails on the second hop | Default to copying media to the node; CredSSP only per profile |
| Lab media and license availability | WP8 delayed | Evaluation media is enough for the lab |

## See also

- [SQL Install Wizard specification](../spec/sql-install-wizard-spec.md)
- [PowerShellUniversal.Plaster](https://github.com/steviecoaster/PowerShellUniversal.Plaster)
- [Sampler](https://github.com/gaelcolas/Sampler)
- [dbatools `Install-DbaInstance`](https://dbatools.io/Install-DbaInstance/)
