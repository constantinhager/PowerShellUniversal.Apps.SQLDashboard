# Phase 1 plan: standalone MVP

This plan breaks phase 1 of the
[SQL Install Wizard specification](../spec/sql-install-wizard-spec.md) into
ordered work packages with exit criteria. It is written for the engineers who
build phase 1 and the reviewer who accepts it. The specification stays the
source of truth; this plan only decides order, scope cuts, and how each part
is proven.

| Field | Value |
| --- | --- |
| Status | Draft 0.7 |
| Date | 2026-12-17 |
| Specification | Draft 0.13 |
| Phase | 1, standalone MVP |

## Contents

1. [Scope](#scope)
1. [Plan decisions](#plan-decisions)
1. [Repository layout](#repository-layout)
1. [Install run model](#install-run-model)
1. [Roles and customer isolation](#roles-and-customer-isolation)
1. [Work packages](#work-packages)
1. [Data schema for phase 1](#data-schema-for-phase-1)
1. [Definition answers](#definition-answers)
1. [Built-in steps for standalone](#built-in-steps-for-standalone)
1. [Package content rules](#package-content-rules)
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
- Secret scan and parse check over every generated package; PSScriptAnalyzer
  over the static package files in CI.
- Install run model: one run host executes the package and reaches the nodes
  over WinRM (P8).
- Per-customer PSU roles, created inside PSU by the app (P9), and customer
  isolation on every read and write.
- Delivery as a Universal module from a file share, Azure Artifacts, ACR, or
  a Git checkout copied to `Repository\Modules` (spec Q21).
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

In phase 1, a gMSA must already exist, and SPNs are registered only where the
deploy identity has the rights; otherwise the SPN step reports the missing
SPN (see [Built-in steps for standalone](#built-in-steps-for-standalone)).
Handoff to the AD team arrives in phase 2.

## Plan decisions

These decisions are not in the specification, except P11, which the
specification records as Q35. P1 to P10 were confirmed on 2026-12-10, P11 and
P12 on 2026-12-12.

| # | Decision | Why | Status |
| --- | --- | --- | --- |
| P1 | Scaffold the module with Sampler only (`SimpleModule`); the `.universal` folder and the app pages are added by hand and ship inside the built module | One scaffold and one build for runtime code, tests, versioning, and packaging | Confirmed |
| P2 | Policies wait for phase 2; phase 1 merges layers and computes defaults only | Matches the delivery phases; the merge engine keeps a hook for policies | Confirmed |
| P3 | A customer table and a `CustomerId` on profiles and definitions exist from the first schema version | Adding tenancy later means migrating every row | Confirmed |
| P4 | When the package runs by hand, secret references resolve through `Microsoft.PowerShell.SecretManagement` on the run host | Phase 1 has no pipeline to map secret names | Confirmed |
| P5 | SQLite access through `Microsoft.Data.Sqlite` loaded by the module from `lib/`, pinned to the versions the current PSU release ships (2027.1.1: `Microsoft.Data.Sqlite` 10.0.10, SQLitePCLRaw 2.1.11); spike S1 confirms it loads in the app's PSU environment | One managed library with its native `e_sqlite3.dll` for PowerShell 7; the module never loads files from the PSU installation folder, whose path and content change with PSU releases | Confirmed |
| P6 | Generated data files are rendered by a deterministic `.psd1` serializer; the orchestrator, steps, and tests are static files | Rule A2 without a template engine dependency | Confirmed |
| P7 | CI uses Sampler's GitHub Actions template (changed 2026-12-18 from the Azure Pipelines template, after the code moved to GitHub) | The workflow sits next to the code and publishes previews and releases to the PowerShell Gallery and GitHub Releases; Azure Artifacts and ACR stay manual install paths | Confirmed |
| P8 | The package runs on one run host that reaches the nodes over WinRM | Same model as the phase 4 pipeline agent; no second hop for media | Confirmed |
| P9 | The app creates the per-customer roles inside PSU | No role administration outside PSU; roles follow customers | Confirmed |
| P10 | Rule N1 means the same content hash, not a byte-identical zip | The zip compressor can change with the .NET runtime of the current PSU release | Confirmed |
| P11 | The module and the app run on PowerShell 7 only, in the app's own PSU environment `SqlInstallWizard` (type PowerShell 7) that the module ships in `.universal/environments.ps1`; neither the PSU integrated environment nor Windows PowerShell 5.1 is supported | Windows PowerShell 5.1 gets no new features; a dedicated process keeps the module's assemblies out of the PSU server process and away from other apps; one runtime halves the test matrix | Confirmed |
| P12 | Spike S1 and all PSU tests run on the LAB PSU host with the built module copied there, never on a developer's own PSU installation | Results match the target setup, and developer machines stay unchanged | Confirmed |
| P13 | PSFramework does logging and configuration in the app and the orchestrator. Modules are not pinned exactly, except Pester: packages require dbatools and PSFramework in at least the tested version, and the run host uses its newest installed version; Pester stays at exactly 6.3.0; manifests use `ModuleVersion`, the build fetches `latest`. The app reads its database, package, and log folders from `SqlInstallWizard.*` settings and logs audit and access-denied messages as JSON lines. The orchestrator logs one JSON lines file per node and one per run and keeps only run-host settings (`SqlInstall.*`); what is installed comes only from package data | Its logging queue is safe across the parallel node jobs; administrators override settings with `Set-PSFConfig` and `Register-PSFConfig` instead of editing code; exact pins would need a release for every module release, while a QA test checks the template's dbatools calls against the newest dbatools on every build; Pester majors break test files | Confirmed |
| P14 | SQL Server setup runs on the node as SYSTEM in a short-lived scheduled task, with a configuration file only SYSTEM and administrators can read, deleted after setup; CredSSP stays off | Setup over WinRM cannot validate gMSAs and groups in Active Directory (double hop); SYSTEM acts as the computer account and needs no delegated credentials | Confirmed |
| P15 | A customer is never deleted, only deactivated on the customer admin page: the app marks it deactivated (`Customer.DeactivatedAt`, `DeactivatedBy`, migration `0002`), so no customer role grants access to it, also not to an Administrator outside the admin page, and then removes its PSU roles. Its definitions, versions, and packages stay. Reactivating recreates the PSU roles from the recorded identity groups and clears the mark | Rule W4 and the database triggers forbid deleting saved definition versions; deactivating keeps the audit trail and makes the step reversible | Confirmed |

P8 to P10 resolve review findings F1, F3, and F5 of the engineering review on
2026-12-10; all other findings F2 to F20 are worked into the sections below.

### Scaffolding

WP0 scaffolds the project with Sampler and then adds the PSU app files by
hand:

```powershell
$newSampleModuleParameters = @{
    DestinationPath   = $env:TEMP
    ModuleType        = 'SimpleModule'
    ModuleName        = 'PowerShellUniversal.Apps.SQLDashboard'
    ModuleAuthor      = 'Constantin Hager'
    ModuleDescription = 'SQL Server install wizard for PowerShell Universal'
}
New-SampleModule @newSampleModuleParameters
```

The scaffold goes to a temporary folder first, because the repository folder
already holds `docs/`, `.memory-bank/`, `.gitignore`, and `.gitattributes`.
Copy only the files that do not exist in the repository yet.

The PSU app files added by hand:

- `source/.universal/dashboards.ps1` registers the app with `New-PSUApp`,
  naming `Module`, `Command = 'New-UDSQLDashboardApp'`, `BaseUrl`,
  `Environment`, `Authenticated = $true`, and the roles from WP6.
- `source/Public/New-UDSQLDashboardApp.ps1` returns the app built by
  `source/dashboards/App.ps1`, which loads the pages under
  `source/dashboards/pages/`.
- `build.yaml` copies `dashboards/`, `.universal/`, `Data/`, `lib/`, and
  `PackageTemplate/` into the built module with `CopyPaths`.

## Repository layout

```text
PowerShellUniversal.Apps.SQLDashboard/
  build.ps1, build.yaml, RequiredModules.psd1, Resolve-Dependency.*
  GitVersion.yml, .github/workflows/ci.yml, LICENSE, CHANGELOG.md, README.md
  .build/                    # custom task: coverage per area (N6)
  source/                    # Sampler SimpleModule (P1)
    PowerShellUniversal.Apps.SQLDashboard.psd1
    PowerShellUniversal.Apps.SQLDashboard.psm1   # empty; ModuleBuilder fills it
    Public/                  # New-UDSQLDashboardApp and functions admins call
    Private/                 # data access, merge, serializer, validators
    dashboards/
      App.ps1                # New-UDApp with the pages
      pages/                 # start page, wizard, admin pages
    .universal/
      dashboards.ps1         # New-PSUApp registration
      roles.ps1              # base role SqlWizard-User (P9)
      schedules.ps1          # daily SQLite backup, added in WP7
    Data/
      Migrations/            # 0001-initial.sql, 0002-...
      Seed/                  # baseline profile, SQL lifecycle
    lib/                     # Microsoft.Data.Sqlite, SQLitePCLRaw, e_sqlite3.dll
    PackageTemplate/         # static orchestrator, built-in steps, tests
  tests/
    QA/                      # manifest, help, PSScriptAnalyzer, .universal present
    Unit/                    # one file per public and private function
    Golden/                  # expected packages, compared by content hash
    Integration/             # generate and run on the lab
  lab/                       # LAB deployment and module copy scripts (P12)
  docs/
    spec/
    plan/
```

`.gitattributes` pins `source/PackageTemplate/**` to CRLF and marks
`tests/Golden/**` as binary, so a checkout never changes the bytes that the
content hash covers.

## Install run model

The package runs on one **run host** inside the target network (P8). In
phase 1 an engineer starts it by hand; in phase 4 a pipeline agent on the
same kind of host starts it.

```mermaid
flowchart LR
    eng["Engineer or<br/>pipeline agent"]
    subgraph rh["Run host, PowerShell 7"]
        orch["Install-SqlServer.ps1<br/>dbatools, PSFramework, Pester"]
        sm["SecretManagement vault<br/>resolves secret references"]
        log[("Transcript, JSON log,<br/>checkpoint per node")]
    end
    share[("Media share")]
    n1["Node 1"]
    n2["Node 2"]

    eng --> orch
    orch --> sm
    orch --> log
    orch -->|"read media"| share
    orch -->|"WinRM: copy media,<br/>run steps"| n1
    orch -->|"WinRM: copy media,<br/>run steps"| n2
```

- **Run host:** Windows Server or Windows client with PowerShell 7, the
  required dbatools, PSFramework, and Pester versions (P13), `Microsoft.PowerShell.SecretManagement`
  with a registered vault, read access to the media share, and WinRM (5985 or
  5986) to every node. The run identity is a local administrator on the nodes.
- **Nodes:** WinRM enabled; no extra modules except what the prerequisite step
  installs.
- **Parallel nodes:** node-local phases run in one thread job per node; each
  job opens its own `PSSession`.
- **Media:** the run host copies setup and CU files to the node with
  `Copy-Item -ToSession` and checks their SHA-256 hashes. No second hop is
  needed, so CredSSP stays off. In media mode CredSSP setup reads the share
  as the node's computer account (see setup as SYSTEM below), so the share
  must grant read access to the node computer accounts.
- **Setup as SYSTEM (WP5 LAB finding):** SQL Server setup started in a WinRM
  session fails with "Access is denied" while validating gMSAs and groups,
  because the session cannot pass the user's credentials on to the domain
  controller. The orchestrator therefore writes setup's configuration file
  to a folder only SYSTEM and administrators can read, runs `setup.exe` as
  SYSTEM in a short-lived scheduled task, and deletes the file right after
  setup. SYSTEM acts as the computer account, which can read Active
  Directory and retrieve the gMSA password; no credential is delegated.
  Passwords of domain-user accounts and sa exist on the node only in that
  file during setup.
- **SQL connections (WP5 LAB finding):** dbatools encrypts connections and
  validates the server certificate. Without `tlsThumbprint` the instance has
  only its self-signed certificate, so the orchestrator trusts it for its own
  connections, still encrypted; with `tlsThumbprint` it validates the
  certificate, and the TLS step restarts the engine at once so the later
  steps see it. The trust is set per connection, never in the dbatools
  defaults of the run host.
- **Secrets:** the run host resolves secret reference names through
  SecretManagement (P4) into `PSCredential` objects in memory; nothing is
  written to disk or logs.
- **Reboot and resume:** after a step with `RequiresReboot`, the orchestrator
  writes a checkpoint per node on the run host, calls
  `Restart-Computer -Wait -For WinRM -Timeout`, reopens the session, and
  resumes after the last completed step. A rerun of the whole package resumes
  the same way.
- **Logs:** `Start-Transcript` and a structured JSON log per node on the run
  host. The `Validate` phase scans both logs for secret patterns.

## Roles and customer isolation

The app creates its roles inside PSU (P9).

- The module ships one base role, `SqlWizard-User`, in `.universal/roles.ps1`.
  The app's `New-PSUApp` registration in `.universal/dashboards.ps1` requires
  authentication and `SqlWizard-User` or `Administrator`.
- When an administrator adds a customer on the admin page, the app creates
  that customer's roles with `New-PSURole`, each mapped to the identity group
  the administrator names. Phase 1 creates `<Customer>-Reader` and
  `<Customer>-Author`. `<Customer>-StepMaintainer` and
  `<Customer>-OwnerTeam-<Team>` follow in phase 2, `<Customer>-Publisher` in
  phase 4. The administrator can later map either role to another group.
  PSU has no command to change a role, so the app removes the role and
  creates it again under the same name with the new group's claim, and
  restores the old role if a step fails. For a deactivated customer only the
  recorded group changes.
- Role creation runs only from the admin page. The page calls `New-PSURole`
  without connection parameters, so under PSU's default API security model
  `Strict` the call runs with the signed-in administrator's own rights. No
  app token is stored, and `-Integrated` is not used (spike S1 test 3).
- The `CustomerRole` table maps every created role to its customer and
  permission. A member of a customer role also needs `SqlWizard-User`; the
  admin page shows both groups.
- Each created role carries one claim: by default the Windows group SID
  claim, with the SID looked up from the `DOMAIN\Group` the administrator
  enters. An OpenID Connect setup changes the setting
  `SqlInstallWizard.Role.ClaimType` to its groups claim and enters the claim
  value as it is. PSU roles and database rows are created together: a
  failure removes the roles the call created (WP6).
- LAB finding (2026-12-16): with Windows authentication, PSU 2027.1.1 passes
  the user's group SIDs to the app in `$Roles` but does not add the roles
  mapped to those SIDs by claim. The app's access check therefore grants a
  customer role for the role name or for the claim value of the role's
  identity group, looked up from the recorded group and cached for 15
  minutes. The PSU roles stay, for PSU's own resource permissions and for
  providers whose claim mapping works.
- Pages call only the exported `*-SqlWizardApp*` commands. These read the
  signed-in user from PSU's `$User` and `$Roles` in the calling endpoint and
  have no user or role parameters, so a page cannot act for anybody else.
- Every read and every write in the data access layer resolves the caller's
  PSU roles to allowed customers and permissions. Saving, cloning,
  generating, and downloading by ID are checked like reads, so a guessed ID
  from another customer returns nothing. Only `Administrator` sees all
  customers.

## Work packages

```mermaid
flowchart LR
    wp0["WP0 Scaffold<br/>Sampler, PSU app files, QA"]
    s1["S1 Spike<br/>SQLite, stepper,<br/>roles, packaging"]
    lab["LAB<br/>AutomatedLab<br/>environment"]
    wp1["WP1 Data access<br/>migrations, SQLite"]
    wp2["WP2 Domain and<br/>validation"]
    wp3["WP3 Merge engine<br/>layers, computed defaults"]
    wp4["WP4 Generator<br/>serializer, content hash"]
    wp5["WP5 Orchestrator and<br/>built-in steps"]
    wp6["WP6 PSU app<br/>wizard, list, admin"]
    wp7["WP7 Delivery<br/>feeds, coexistence, backup"]
    wp8["WP8 Acceptance<br/>lab install"]
    wp9["WP9 SSMS<br/>layout, required version,<br/>install and report"]

    wp0 --> s1
    lab --> s1
    s1 --> wp1
    s1 --> wp6
    s1 --> wp7
    wp0 --> wp1 --> wp2 --> wp3 --> wp4
    wp0 --> wp5 --> wp4
    lab --> wp5
    lab --> wp8
    wp3 --> wp6
    wp4 --> wp6
    wp6 --> wp7 --> wp8
    wp4 --> wp8
    wp8 --> wp9
```

WP5 and LAB do not depend on the database, so a second engineer can build
them in parallel with WP1 to WP3.

| WP | Content | Size | Exit criterion |
| --- | --- | --- | --- |
| WP0 | Scaffold with Sampler `SimpleModule` (P1); add the PSU app files, `GitVersion.yml`, QA tests, `azure-pipelines.yml` (P7; replaced on 2026-12-18 by the GitHub Actions workflow `.github/workflows/ci.yml`, which also publishes to the PowerShell Gallery and GitHub Releases), and the `.gitattributes` rules for package files; `build.yaml` copies `dashboards/`, `.universal/`, `Data/`, `lib/`, and `PackageTemplate/` | S | `./build.ps1 -ResolveDependency -Tasks test` is green; the built module imports and exports `New-UDSQLDashboardApp`; a QA test finds `.universal/dashboards.ps1` in the built module |
| S1 | On the LAB PSU host (P12): load `Microsoft.Data.Sqlite` from `lib/` in a separate PSU PowerShell 7 environment (P11) and check for a clash with PSU's own SQLite assemblies; build a three-step `New-UDStepper` with `-OnValidateStep`, draft save, and jump back; create and remove a role with `New-PSURole` from an app; publish the scaffold with Sampler's packaging task and with `Publish-PSResource` to the LAB file share feed, then install it | S | Written spike result names the app's PowerShell 7 environment, lists stepper limits, confirms role creation, and proves `.universal/` survives both packaging paths |
| LAB | `lab/Deploy-SqlWizardLab.ps1` with AutomatedLab on Hyper-V: one NAT network that gives every machine outbound internet access, domain controller with a KDS root key for gMSAs, PSU host with PowerShell 7 and PSU from local installers under the free Devolutions developer license, plus the media share and a file share module feed, run host with PowerShell 7, two SQL nodes with data disks and no SQL Server; `lab/Copy-SqlWizardModule.ps1` copies the built module into `Repository\Modules` on the PSU host | S | Lab deploys and tears down from one script and completes an existing lab on a rerun; the PSU host reaches the internet; the run host reaches both nodes over WinRM; the copied module appears in PSU |
| WP1 | Data access layer: connection per call with pooling off (pooled connections keep the file locked, which blocks backup moves and restores), WAL mode and busy timeout, parameterized queries only, versioned migrations, seed data, customer checks on every read and write | M | Unit tests create, migrate, and reopen a database; a second migration run changes nothing; cross-customer read, save, clone, generate, and download tests return nothing |
| WP2 | Definition schema, input validation by type and pattern, standalone topology validator, SQL lifecycle filter, versioning, drafts, and clone | M | Invalid names, paths, ports, and accounts are rejected; names fail outside their patterns (see [Package content rules](#package-content-rules)); virtual accounts refused for non-standalone topologies |
| WP3 | Merge of baseline, environment, site, definition, and node layers; computed defaults for max memory, MAXDOP, and TempDB files from node facts; layer of origin recorded per value; media mode (copy or CredSSP) as a profile setting | M | Table-driven tests cover every layer winning and every computed default |
| WP4 | Deterministic `.psd1` serializer, package assembly, `manifest.json`, content hash, zip, secret scan, parse check of every rendered file | L | The same definition version gives the same content hash twice and on another machine; a planted secret blocks generation; hostile strings round-trip as data |
| WP5 | `Install-SqlServer.ps1` on the run host (P8): WinRM sessions, parallel node jobs, media copy with hash check, built-in steps with Test and Set, `-WhatIf`, reboot checkpoint and resume, service restart, transcript and JSON log, run-time recomputation of computed defaults, Pester end-state tests | L | Unit tests with mocked dbatools pass; on LAB a second run reports no change and a forced reboot resumes at the next step |
| WP6 | Start page, wizard steps 1 to 6, 8, 10 (with the diff to the previous version), and 11; node facts input with optional lookup; version admin page; customer admin page that creates roles; download | L | A timing test runs each step's validation 20 times on the LAB PSU host with the 95th percentile under 2 seconds (N3); a Reader cannot save; a member of one customer sees nothing of another |
| WP7 | Universal module packaging; install from file share, Azure Artifacts, ACR, and a Git checkout copied to `Repository\Modules`; database, packages, and backups under `%ProgramData%\SqlInstallWizard` with one ACL; daily backup schedule | M | Before and after install and removal, the PSU resource export (`Get-PSUApp`, `Get-PSUScript`, `Get-PSUEndpoint`, `Get-PSUSchedule`, `Get-PSURole`) and a file hash list of `Repository` without the module folder are identical (N8) |
| WP8 | On LAB, install a gMSA definition and a virtual-account definition from downloaded packages | M | Phase 1 acceptance criteria pass |
| WP9 | SSMS (spec Q36, user request 2026-12-17): step 8 option; required SSMS version and each customer's layout share on the Software admin page, with the release channel check and a layout script per customer; package records both; Prerequisite checks the layout on nodes that need SSMS; step `ManagementStudio` installs or updates SSMS 22 from the layout and reports every node's SSMS version | M | The spec's phase 1 addition criterion passes on LAB: install from the layout with github and Microsoft blocked on the nodes, a second run changes nothing, an older layout stops before setup, and a node with an older SSMS is reported and updated |

Sizes are relative: S is up to a few days, M about a week, L about two
weeks for one engineer.

## Data schema for phase 1

The first migration creates only the tables phase 1 uses, in the shape of
the specification's data model, so later phases add tables rather than
change them.

| Table | Purpose | Notes |
| --- | --- | --- |
| `SchemaVersion` | Applied migrations | One row per migration, with hash |
| `Customer` | Tenancy boundary | Name (P3); `DeactivatedAt`, `DeactivatedBy` (P15) |
| `CustomerRole` | PSU roles the app created | `CustomerId`, role name, permission, identity group (P9) |
| `BaselineProfile` | Global company standards | One row; JSON settings |
| `EnvironmentProfile` | Dev, Test, Prod defaults | `CustomerId`; JSON settings, media mode |
| `SiteProfile` | Site and domain defaults | Refines one environment profile |
| `SqlVersion` | Lifecycle data | Version, extended end date, dbatools support |
| `InstallDefinition` | Identity and owner | `CustomerId`, `SiteProfileId`, name, owner |
| `DefinitionDraft` | Answers in progress | One per definition and user; replaced on every step |
| `DefinitionVersion` | Immutable saved answers | Version, topology, JSON answers, created by and at |
| `Node` | Nodes of a version | Computer name, order, node facts (RAM, cores, volumes), JSON overrides |
| `Step` | Step identity | Name, owner team, built-in flag |
| `StepVersion` | Versions of a step | `StepId`, version, phase, hash |
| `StepSelection` | Steps a version uses | Pins step version and hash |
| `Package` | Generated packages | Content hash, generator version, file path, created by and at |

Rules for the data access layer:

- Every query is parameterized; no SQL is built from wizard input.
- Every read and every write is checked against the caller's customers (see
  [Roles and customer isolation](#roles-and-customer-isolation)); the check
  lives in the data access layer, not in the pages. An item of another
  customer is reported exactly like a missing one: reads return nothing, and
  writes fail with the same not-found error and change no rows.
- `DefinitionVersion` rows are never updated; saving inserts a new one (W4).
  Drafts live only in `DefinitionDraft`.
- The connection opens with `journal_mode=WAL` and a busy timeout, because
  PSU runs pages and schedules in parallel runspaces.
- `DefinitionVersion` and `Node` rows are protected by triggers that reject
  any update or delete. Version numbers are assigned inside an immediate
  transaction.
- Migrations under `Data/Migrations` run once each and are recorded with
  their SHA-256 hash; a changed applied migration or an unknown newer one
  stops the update. Seed files under `Data/Seed` insert missing rows only, so
  a correction to seeded data needs a migration.
- Implementation notes: `Node.NodeOrder` stands for the data model's
  `Order`, a reserved word in SQL. `InstallDefinition.SiteProfileId` may stay
  empty until WP2 makes the site profile a required wizard answer.

## Definition answers

`Test-SqlWizardDefinition` checks these answers; the page converts text input
to numbers and Boolean values before it validates. Topology, SQL Server
version, and nodes are separate fields of a definition version. Any other key
is refused on save.

| Step | Answer | Rule |
| --- | --- | --- |
| 1 | `domain` | Fully qualified domain name |
| 1 | nodes: `ComputerName`, `MemoryGB`, `LogicalCores` | NetBIOS name, unique; optional whole numbers (memory also as `4096 MB`) |
| 2 | `edition`, `mediaPath`, `updatePath`, `productKeySecret` | Express, Developer, Evaluation, Standard, or Enterprise; UNC paths; secret reference name |
| 3 | `features`, `instanceName`, `collation` | Engine required, plus Replication or FullText; instance name pattern |
| 4 | `engineAccount`, `agentAccount` | `type` Gmsa (`DOMAIN\name$`), DomainUser (`DOMAIN\user` and `secretName`), or Virtual (standalone only); Express has no SQL Server Agent and needs no agent account |
| 4 | `authenticationMode`, `saSecretName`, `sysadminGroups` | Windows or Mixed; Mixed needs the sa secret reference; at least one `DOMAIN\group` |
| 5 | `dataPath`, `logPath`, `tempDbPath`, `backupPath` | Local paths without `.` or `..`, on a drive the node's volumes list |
| 5 | `checkAllocationUnit` | Yes or no; the install warns about path volumes without a 64 KB allocation unit |
| 5 | nodes: `Volumes` | Volume check per node: drive letter and size in GB for each drive the paths use; a node without volumes is not checked |
| 6 | `tcpPort`, `openFirewall`, `tlsThumbprint`, `registerSpn` | Port 1024 to 65535 except 1434, 5985, 5986 |
| 8 | `maxMemoryMB`, `maxDop`, `costThreshold`, `tempDbFileCount`, `tempDbFileSizeMB`, `errorLogCount`, `optionalTools` | Optional overrides within fixed ranges; max memory not above the smallest node |
| 8 | `installSsms` | Yes or no (default no); the layout share comes from the customer, the required version from the Software page (WP9). `ssmsPath` is a retired answer: a saved version may hold it, and merge and validation skip it |

## Built-in steps for standalone

| Phase | Step | Backing command |
| --- | --- | --- |
| `PreInstall` | Test operating system, free space, pending reboot | CIM and registry queries |
| `PreInstall` | Ensure the `RSAT-AD-PowerShell` feature (gMSA only) | `Install-WindowsFeature` |
| `PreInstall` | Test gMSA retrieval (gMSA only) | `Test-ADServiceAccount` |
| `PreInstall` | Copy media and CU to the node, check hashes | `Copy-Item -ToSession`, `Get-FileHash` |
| `PreInstall` | Check the 64 KB allocation unit of the data, log, and TempDB volumes (when `checkAllocationUnit`); warns, never formats | `Test-DbaDiskAllocation -NoSqlCheck` |
| `PreInstall` | Set power plan | `Set-DbaPowerPlan` |
| `Install` | Install instance with CU; TempDB file count and size set during setup | SQL Server `setup.exe` with a generated configuration file, run as SYSTEM in a scheduled task (see Install run model) |
| `PostInstall` | Port and firewall | `Set-DbaTcpPort`, `New-DbaFirewallRule` |
| `PostInstall` | TLS certificate | `Set-DbaNetworkCertificate` |
| `PostInstall` | SPN: `Execute` where the deploy identity has AD rights, otherwise `Verify` and report the missing SPN | `Set-DbaSpn`, `Test-DbaSpn` |
| `PostInstall` | Memory, MAXDOP, cost threshold, recomputed from the node's real hardware | `Set-DbaMaxMemory`, `Set-DbaMaxDop`, `Set-DbaSpConfigure` |
| `PostInstall` | Error logs | `Set-DbaErrorLogConfig` |
| `PostInstall` | Restart the SQL service when a step set a restart flag | `Restart-DbaService` |
| `PostInstall` | Optional tools | `Install-DbaMaintenanceSolution`, `Install-DbaWhoIsActive`, `Install-DbaFirstResponderKit` |
| `PostInstall` | ManagementStudio (WP9): install or update SSMS 22 from the customer's layout share when `installSsms`; on every node report the SSMS version and whether it is older than the required version | `vs_SSMS.exe --noWeb --quiet --wait --norestart`, `vs_SSMS.exe update --noWeb`, `vswhere.exe` |
| `Validate` | End-state Pester tests and secret scan of the logs | `SqlServer.Tests.ps1` |

Every step has a Test and a Set function. Set runs only when Test returns
`$false`, which proves rule N2.

Step contract (WP5): a step is `Steps/<Name>/step.psd1` (the manifest fields
of the specification; phase 1 runs only `Scope = 'EveryNode'` and requires
`Idempotent = $true`) and `Steps/<Name>/<Name>.ps1` with
`Test-SqlStep<Name>` and `Set-SqlStep<Name>`, each taking `-Context`, and an
optional `Test-SqlStep<Name>Applicable`. Set returns a hashtable that may ask
for `RebootRequired` or `RestartSqlService`, or report `Status = 'Warning'`
with a `Message`. After Set the orchestrator tests again and fails the step
when the difference remains. The context carries `SqlInstance` (`NODE` or
`NODE\NAME`, for computer-level commands) and `SqlConnection` (`NODE,port`,
for SQL connections without SQL Server Browser).

The gMSA check runs `Test-ADServiceAccount` as SYSTEM in a short-lived
scheduled task on the node: a WinRM session cannot pass the user's
credentials on to the domain controller, and the computer account is the
one that must retrieve the password.

Node facts are wizard inputs with an optional lookup over CIM when the PSU host
can reach the node: RAM and logical cores on step 1, volume sizes on step 5 in
a table with one column per drive the paths use (spec mockups). In the MSP case
it often cannot, so the engineer types them. The orchestrator recomputes every
computed default from the real hardware at run time; explicit overrides are
kept as entered.

Computed defaults (WP3) follow dbatools, so the preview matches the run:

| Setting | Computation | Without the node fact |
| --- | --- | --- |
| `maxMemoryMB` | Total memory minus a reserve of 1 GB plus 1 GB per 4 GB up to 16 GB and per 8 GB above, as in `Test-DbaMaxMemory`; half the memory below 4 GB; Express capped at 1410 MB | Computed at run time |
| `maxDop` | Logical cores, at most 8; the preview assumes one NUMA node, the run uses `Test-DbaMaxDop` | Computed at run time |
| `tempDbFileCount` | Logical cores, at most 8 | Computed at run time |

The effective configuration records the origin of every setting: `Baseline`,
`Environment`, `Site`, `Definition`, `Node`, `Computed`, `RunTime`, or
`Default`. Lists and accounts are replaced as a whole by a later layer.

## Package content rules

Rule N1 means the same content, not the same zip bytes (P10). The package's
identity is its **content hash**.

- The content hash is the SHA-256 of a text list with one line per file,
  `<relative path with /> <SHA-256 of the file bytes>`, sorted ordinally and
  joined with LF. `manifest.json` lists these lines and is itself excluded.
- `Package.ContentHash` stores that value. The zip is only a transport
  container; its bytes may change with the .NET runtime.
- Hashtable keys are written in ordinal sort order; arrays keep their
  defined order.
- Numbers and dates use the invariant culture; dates are ISO 8601 UTC.
- Text files use UTF-8 without BOM and CRLF line endings.
- `manifest.json` contains no generation time. Who and when are stored in the
  `Package` table, not in the package.
- The package also holds no database ids or user names. Its files are
  `Definition.psd1`, `Nodes/<ComputerName>.psd1` (settings, origins, facts),
  `RequiredModules.psd1` (requirements from `Data/PackageDependencies.psd1`),
  `README.md`, the template files except `.gitkeep`, and `manifest.json`.
  A template file that would replace a generated file stops generation.
  The template holds `Install-SqlServer.ps1`, the orchestrator module
  `Modules/SqlInstall`, the built-in steps under `Steps/`, and
  `Tests/SqlServer.Tests.ps1`. This layout replaces the `config/` and
  `steps/` folders the specification sketches. Template files are ASCII
  only, and the orchestrator refuses to run when the content hash of the
  extracted files differs from `manifest.json`.
- Generating a version whose content hash already has a package returns that
  package instead of a new record.

Rendering data safely:

- The serializer writes strings only in single quotes and doubles every
  single-quote character PowerShell accepts: `'`, `‘`, `’`, `‚`, and `‛`.
  It never writes double-quoted strings, and rejects control characters.
- The orchestrator reads data files only with `Import-PowerShellDataFile`.
- Tests round-trip hostile values: quotes of every kind, `$(...)`, newlines,
  and very long strings.
- Computer names follow NetBIOS rules (1 to 15 characters, letters, digits,
  hyphen); definition names match `^[A-Za-z0-9][A-Za-z0-9-]{0,62}$`. The
  generator also asserts that every file path resolves inside the package
  root, so `..`, `\`, and `:` cannot escape it.

Generated packages are stored under `%ProgramData%\SqlInstallWizard\packages`
with the same ACL as the database: the PSU service account and administrators
only.

## Test strategy

| Level | What | Where |
| --- | --- | --- |
| QA | Manifest, exports, comment-based help, PSScriptAnalyzer over module and `PackageTemplate/`, `.universal/` present in the built module and the `.nupkg` | `tests/QA`, every build |
| Unit | Data access on a temporary database, customer isolation, validators, merge, serializer, generator, orchestrator with mocked dbatools | `tests/Unit`, every build |
| Golden files | A fixed definition generates a package whose content hash matches a committed expected package | `tests/Golden`, every build |
| PSU | Pages and `New-UD*` calls against the `Universal` module of the current PSU release (N9) | CI job with `Universal` in `RequiredModules.psd1` |
| Integration | Generate, run from the run host, run again, force a reboot, run Pester end-state tests | `tests/Integration`, LAB only |
| UI | Manual walkthrough with the wireframes as reference; timing test of step validation | WP6 and WP8 |

The timing test is `lab/Measure-SqlWizardStepValidation.ps1`. On the PSU
host it imports the installed app module in a new PowerShell 7 process, uses
a temporary database, and times the command each step runs when the
engineer leaves it: `Save-SqlWizardAppDraft` for steps 1 to 6 and 8, and
`Get-SqlWizardAppReview` (plus `Get-SqlWizardAppPackage` for step 11) for
steps 10 and 11. It measures the module command, not the browser round trip.
LAB result (2026-12-17, module 0.2.0, 20 runs per step after one warm-up run,
all input valid): the medians were 13 to 22 ms, and the highest 95th
percentile was 53 ms (step 2). N3 asks for under 2 seconds, so it is met.

WP7 is split in two slices. Slice 1 covers the file share feed, the copy of
a built module (the Git option), the data folder ACL, and the daily backup.
Slice 2 adds Azure Artifacts and ACR once a feed and a registry exist for the
test (user decision 2026-12-17).

The feed check is `lab/Test-SqlWizardFeedInstall.ps1`. It copies the packed
module into the lab feed `\\SQLLabPSU1\PSRepo` and, on the PSU host, removes
the module, installs it with `Save-PSResource` into `Repository\Modules`,
removes it, and installs it again, with a PSU restart after each step. It
compares a SHA-256 list of every file under `Repository` except the module
folder. PSU stores every resource configured in the instance in the
`Repository\.universal` files, so an unchanged list means no other resource
changed. The `Get-PSU*` export of the N8 criterion needs an app token, which
the lab does not hold: under the `Strict` security model the lab account gets
`Permission denied`. LAB result (2026-12-17, package `0.2.0-ai`): 368 files
equal after install and after removal; the package holds `.universal` and
`lib\e_sqlite3.dll`; PSU answers the app URL with 302 (sign-in) while the
module is installed and 404 without it. Customer roles and the data folder
stay on removal by design (see the README's Remove section).

On LAB the PSU service runs as LocalSystem, so after the app start the data
folders allow only SYSTEM and Administrators, without inherited entries. PSU
names a module script `<Module>\<Command>`: the schedule
`PowerShellUniversal.Apps.SQLDashboard\Backup-SqlWizardDatabase` resolved, and
PSU logged it with the cron `0 2 * * *`.

Installing through **Manage > Modules** (user check, 2026-12-17) needed three
findings. The Sources tab lists the repositories of the PSU service account
and takes only a name and a URL, so the lab feed was registered as SYSTEM
through a one-time scheduled task. SYSTEM then got "access denied" on
`\\SQLLabPSU1\PSRepo`: on its own host's share LocalSystem connects as
`NT AUTHORITY\SYSTEM`, not as the computer account, so the deploy script now
grants SYSTEM read. Discover then failed with "Could not parse version
powershelluniversal.apps" for the search text `SQLDashboard`. The same search
fails with PSResourceGet 1.1.1 (bundled with PSU) and 1.2.1; the full name and
`*SQLDashboard*` work, with prerelease included for `0.2.0-ai`. The README
describes these steps.

WP7 slice 2 (2026-12-17) extends the feed check with `-Feed Acr` and
`-Feed AzureArtifacts`. The user chose an admin install for the Azure feeds:
the lab account installs with `Save-PSResource`, and the PSU service account
gets no Azure sign-in, so Manage > Modules for the Azure feeds is out of
scope. For ACR the script publishes from the Hyper-V host and hands the PSU
host a short-lived Azure access token in a SecretStore vault of the lab
account, which the repository's `CredentialInfo` names (secret name = tenant
ID). It removes the secret and the registration afterwards. The first token
came from Az PowerShell, which was signed in to another tenant than the
registry's subscription; ACR answered "unknown tenantId", so the script takes
the token from the Azure CLI for the registry's subscription. LAB result
(2026-12-17, Basic registry `sqlwizardlab41da` in `rg-sqlwizard-lab`, package
`0.2.0-ai`): 368 files equal after install and after removal, `.universal` and
`lib\e_sqlite3.dll` present, HTTP 404/302/404/302, no secret left on the PSU
host. The registry and its resource group were deleted after the slice (user
decision).

For Azure Artifacts the user stored the PAT in a SecretStore vault on the
Hyper-V host; the script publishes with it and hands it to the PSU host the
same way as the ACR token. PSResourceGet 1.2.1 on the PSU host has no
`-CredentialProvider` parameter and asked for the Azure Artifacts Credential
Provider on the `pkgs.dev.azure.com` URL even with `CredentialInfo` set;
`Save-PSResource -Credential` avoids that. LAB result (2026-12-17, feed
`sqlwizard` in project `constantinhager/sqlwizard`, package `0.2.0-ai`): 368
files equal after install and after removal, `.universal` and
`lib\e_sqlite3.dll` present, HTTP 404/302/404/302, no secret left on the PSU
host. WP7 is done.

WP8 runs in four slices (user decisions 2026-12-17; slice 4 added the same
day, see below). Slice 1 prepares the
lab with `lab/Initialize-SqlWizardAcceptance.ps1`: the gMSA `sqlsvc2` for
SQLLabSQL2, the run host's modules and its access to both nodes and the
media share, and the Hyper-V checkpoint `BeforeWP8` of both SQL nodes. Slice
2 runs two definitions that the user builds in the app and downloads: a gMSA
default instance on SQLLabSQL2 (criterion 1) and a virtual-account named
instance `VA` on port 14330 on SQLLabSQL1, next to the WP5 default instance
(criterion 2). `lab/Invoke-SqlWizardAcceptanceRun.ps1` runs each package
twice on SQLLabRUN1 (the second run is criterion 3), reads the service
accounts, and copies the logs to `lab\results\wp8`. Slice 3 fixes what the runs
find and closes phase 1. SQLLabSQL2 held a virtual-account default instance
from a test on 2026-12-16 (checkpoint `VirtualAccount`); it was restored to
the checkpoint `WP5-accepted` before `BeforeWP8` was taken (user decision).

Slice 2 ran on 2026-12-17; results are in `lab\results\wp8\<package>` (the slice 2 reports were first written to `output\wp8`, which the build empties; their run logs were copied back from the run host).
`WP8-Virtual-v2` installed the named instance `VA` on SQLLabSQL1 as
`NT Service\MSSQL$VA` in 2.9 minutes; the second run changed nothing, and
the end-state tests passed in both runs (6 of 6). `WP8-Gmsa-v1` installed
the default instance on SQLLabSQL2 as `sqlwizard\sqlsvc2$` in 7.2 minutes,
with the same second-run and test results, at the third attempt. The first
attempt failed at the Spn step: the earlier test had left its SPNs on the
SQLLABSQL2 computer account, because restoring a VM does not roll back AD,
and AD refused them for the gMSA as duplicates. The second attempt skipped
every step as resumed, because the failed run had left its checkpoint
unfinished. The SPNs were removed with `setspn -D`, SQL2 was restored to
`BeforeWP8`, and the run script now removes the package's checkpoints
before run 1. Slice 3 fixes three findings in the package:

| Finding | Fix |
| --- | --- |
| `Set-DbaSpn` does not throw when AD refuses a duplicate SPN; the step reports only that its test still finds a difference | Read the result of `Set-DbaSpn`; when another account holds the SPN, fail with that account and the `setspn -D` and `setspn -S` commands (Kerberos would issue tickets for the holder, so Windows logins fail with "Cannot generate SSPI context", seen on LAB); when only rights are missing, warn; never remove an SPN from another account; wizard step 6 checks the SPNs in AD before the install |
| A failed run leaves the node's checkpoint in progress, so the next run skips the completed steps without testing them, also after the node was fixed or restored | A failed node ends its checkpoint, so the next run tests every step; only a run that stopped without a result resumes |
| A port that another instance on the node already uses passes until the install or the service start fails | The Prerequisite step checks that no other process listens on the TCP port (the spec keeps no inventory of instances) |

Slice 3 fixed the three findings (2026-12-17) and checked each on LAB with
packages generated from the new template. With the port SPN moved back to the
SQLLABSQL2 computer account, `WP8-Gmsa-v1` stopped at the Spn step with the
holder and the setspn commands, and nothing changed; a first version that
only warned was followed by a failed ResourceSetting step ("Cannot generate
SSPI context"), which is why a held SPN now fails the step. `WP8-Virtual-v3`,
the virtual-account definition with port 1433, stopped at the Prerequisite
step ("TCP port 1433 is already in use by service MSSQLSERVER"), changed
nothing, and left its checkpoint as `Failed`. After the SPN moved back to the
gMSA, `WP8-Gmsa-v1` and `WP8-Virtual-v2` ran twice each with no change and
all end-state tests passed. Wizard step 6 gained **Check in AD**, which showed
the held SPN as a conflict on LAB. The acceptance script now works through one
remote session per machine, because `Invoke-LabCommand` and
`Copy-LabFileItem` hung now and then, and writes to `lab\results\wp8`.

Slice 4 tests the optional tools of step 8, which no acceptance criterion
covered and which had run only in unit tests (user decision 2026-12-17). The
review found that the OptionalTool step let dbatools download sp_WhoIsActive
and the First Responder Kit from GitHub, against N5 (offline media). A first
fix named a UNC folder with the archives in step 8; `WP8-Virtual-v5` (all
three tools, port 14330) passed with it on LAB on 2026-12-17: run 1 installed
the three tools, run 2 changed nothing, 6/6 end-state tests. As the user
asked how an administrator gets the archives, the folder was replaced the
same day (user decision): the new admin page **Tool archives** downloads
them from GitHub on the PSU host or takes an upload, and every package
carries `Tools/<Tool>.zip` for the tools it chooses; Generate stops when one
is missing. The OptionalTool step passes the archive as `-LocalFile`; a
package without it leaves the tool to dbatools, and the Prerequisite step
stops the run when the run host then has no cached copy and no route to
github.com. On LAB the user filled the page from GitHub and by upload, saw
Generate refuse a definition whose tool had no archive, and generated
`WP8-Virtual` v6, whose package carries `Tools/MaintenanceSolution.zip`,
`Tools/WhoIsActive.zip`, and `Tools/FirstResponderKit.zip`. For an offline
proof SQLLabRUN1 had github.com blocked in its hosts file and no cached
sp_WhoIsActive, and sp_WhoIsActive was dropped on SQLLabSQL1. On 2026-12-17
`WP8-Virtual-v6-BA2FE55FEEF1` passed: run 1 "Installed WhoIsActive." from
the package's archive, run 2 changed nothing, 6/6 end-state tests in both
runs; the block was removed afterwards. At the user's request the page also
shows whether GitHub has a newer version of each archive.

WP9 adds SSMS, which the user asked for on 2026-12-17 (spec Q36 and Q37).
Phase 1 builds what works without line of sight from PSU to the nodes;
everything that needs results to travel back to PSU waits for the channels
of later phases:

| Part | When | Why then |
| --- | --- | --- |
| Step 8 check box `installSsms`; the layout share per customer on the Software page, with a script that creates or refreshes the layout in the customer network | WP9 | The install files stay at the customer (user decision 2026-12-18); the run host reaches the share; the package stays small |
| Required SSMS version on the **Software** admin page (the Tool archives page renamed), checked against the release channel manifest at most once an hour, taken by the administrator or typed when PSU has no internet; Generate records it in the package | WP9 | PSU reaches Microsoft (Q8); a package pins the version like the tool archives |
| Prerequisite: layout version against the required version | WP9 | Stops before setup, with the refresh command, instead of installing an old SSMS |
| Step `ManagementStudio`: install or update SSMS 22 from the layout, otherwise report; every node's SSMS version and whether it is older go into the run log and the run summary | WP9 | The engineer sees the result at the run host, which is all phase 1 has |
| Signed result file with the node inventory, uploaded on the owner team page; PSU shows each node's SSMS version and flags older ones | Phase 2 | Needs the manual verification channel and its signatures (V1 to V5) |
| Required SSMS version per customer or environment | Phase 2 | Needs the policy layers |
| Inventory as a pipeline artifact | Phase 4 | Needs the pipeline channel |
| Runner (relay) in the customer network: outbound HTTPS only, registration token, HMAC-signed inventory on a schedule between runs; optionally refreshes the layout from Microsoft where its host has internet; PSU publishes only the relay API behind a reverse proxy, or a broker such as Azure Service Bus where the MSP publishes nothing | Phase 5 | Needs the relay and its registration (O1 to O3); see the spec's Node inventory |

WP9 runs in four slices:

1. **LAB facts:** create an en-US layout of the current release and one of
   an older release (fixed-version bootstrapper from the release history) on
   the lab media share; install by hand from the share with `--noWeb` on a
   node that cannot reach Microsoft. Record the layout size, whether the
   Visual C++ redistributable and the certificates the offline install needs
   are present, how `vswhere.exe` and the instance `state.json` report the
   installed version, and whether `vs_SSMS.exe update --noWeb` works from a
   UNC path or needs a local copy. The answers decide the step's commands.
1. **App:** Software page with the SSMS card, the stored required version,
   step 8 fields and their validation, the step 8 note when Microsoft has a
   newer version, and the generator's record of the version.
1. **Package:** layout check in Prerequisite, step `ManagementStudio` with
   Test and Set, the SSMS lines of the run summary, and unit tests.
1. **LAB acceptance:** the WP9 exit criterion; Microsoft and github.com
   blocked on the nodes and the run host during the runs.

Slice 1 ran on LAB on 2026-12-18 with SQLLabSQL2 (Windows Server 2025, SQL
Server 2022) cut off from the internet by removing its default route; the
lab firewall is off, so a firewall rule does not block anything there. The
facts that decide slices 2 and 3:

| Question | Answer on LAB |
| --- | --- |
| Layout | `vs_SSMS.exe --layout <folder> --lang en-US --quiet --wait` built 22.13.2 and 22.12.1 (fixed-version bootstrapper from the release history) in about 3 minutes each, 3.2 GB and about 460 files each. `<layout>\ChannelManifest.json` names the version in `info.productDisplayVersion` |
| Install from the share | `<layout>\vs_SSMS.exe --noWeb --noUpdateInstaller --quiet --wait --norestart`, started from the UNC path as SYSTEM in a scheduled task (the computer account reads the share, as for SQL Server setup): exit 3010 (restart required) after 7.6 minutes |
| Certificates | Without internet the first attempts stopped after seconds with exit 5003, "Signature verification failed ... InvalidCertificate" in `C:\Windows\SystemTemp\dd_bootstrapper_*.log`. Both Microsoft roots of the layout's `certificates` folder were already trusted; the missing piece was the intermediate **Microsoft Windows Code Signing PCA 2024** (issued by Microsoft Root Certificate Authority 2010, valid to 2035, thumbprint `D30F05F637E605239C0070D1EA9860D434AC2A94`), which the layout does not contain and a machine with internet fetches by itself. With it in `LocalMachine\CA` the install passed |
| Update from the share | After the restart, `<newer layout>\vs_SSMS.exe update --noWeb --noUpdateInstaller --quiet --wait --norestart --installPath "<path>"` updated 22.12.1 to 22.13.2: exit 0 after 6.4 minutes. The same command again: exit 0 after 0.2 minutes, nothing changed. The instance records the new layout path |
| Installed version | The uninstall key `SQL Server Management Studio 22` has `DisplayVersion` 22.13.2 and `InstallLocation`; `vswhere.exe -products *` gives the same with `productId` `Microsoft.VisualStudio.Product.Ssms` and `catalog.productDisplayVersion`, but `vswhere.exe` exists only after the first SSMS 22 install. `SSMS.exe` carries the build number (22.13.12514.329) |
| Visual C++ | The 14.29 runtime that SQL Server setup installs was enough |

Decisions from slice 1 for slices 2 and 3:

- The step reads the installed version from the uninstall keys, which also
  find SSMS 20 and earlier, and needs no `vswhere.exe`.
- The app ships the public PCA 2024 certificate in the package template, so
  every package carries it as
  `Certificates/MicrosoftWindowsCodeSigningPCA2024.crt` (PEM, because the
  template keeps only ASCII files). The step adds it to
  `LocalMachine\CA` when it is missing and checks the thumbprint first. An
  intermediate certificate adds no trust anchor; the Microsoft roots must
  already be trusted, which the Prerequisite step checks, because adding a
  root to a customer's server is not the package's decision.
- Exit 3010 makes the step ask for a restart (`RebootRequired`); the
  orchestrator restarts and goes on. Exit 5003 reports the signature error
  and the bootstrapper log line.
- The step installs and updates with `--noUpdateInstaller`, and it compares
  versions itself before it starts the installer, so a current node never
  runs it.

Slices 2 and 3 were built on 2026-12-18 (branch `ai/wp9-ssms`):

- **App:** the admin page **Tool archives** is now **Software** (`/software`)
  with an SSMS card above the community tools. It shows the required
  version, who set it and when, and the current version of the release
  channel (`Get-SqlWizardAppSsmsVersion -CheckMicrosoft`, setting
  `SqlInstallWizard.Ssms.ChannelUri`); **Require <version>** takes it, or an
  administrator types one (`Set-SqlWizardAppSsmsVersion`, major version 22
  only). The version lives in the new table `SoftwareRequirement`
  (migration `0003-software-requirement.sql`). Generate writes
  `ssmsRequiredVersion` (origin `Administrator`) into every node whenever a
  version is set.
- **Design change after the first LAB run (user decision, 2026-12-18):** an
  author does not care where the install files are, and an administrator
  should not build the layout by hand; the install files stay in the
  customer network and never enter a package. Step 8 is only the check box.
  The Software page lists the customers with their **SSMS layout share**
  (column `Customer.SsmsLayoutPath`, migration
  `0004-customer-ssms-layout.sql`, `Set-SqlWizardAppSsmsLayout`) and offers
  **Download script** per customer (`Get-SqlWizardAppSsmsLayoutScript`): the
  script downloads the evergreen bootstrapper, checks its Microsoft
  signature, runs `vs_SSMS.exe --layout <share> --lang en-US`, and checks the
  layout version against the required one; run again, it refreshes the
  layout in place. Generate writes the customer's share as `ssmsPath`
  (origin `Customer`) and stops when a node installs SSMS and the version or
  the share is missing. The retired answer `ssmsPath` stays readable in
  saved versions (`Get-SqlWizardAnswerName -Retired`).
- **Package:** step `ManagementStudio` (PostInstall, order 110, after
  OptionalTool). The step names avoid `Ssms` because the analyzer reads it
  as a plural noun. Test compares the newest SSMS 22 of the uninstall keys
  with `ssmsRequiredVersion`; Set adds the PCA 2024 certificate and runs
  the layout's `vs_SSMS.exe` as SYSTEM through the new
  `Invoke-SqlInstallSystemCommand` (setting `SqlInstall.Ssms.TimeoutMinutes`,
  60). Prerequisite stops before setup when the required version is
  missing, the layout is unreadable or older, or a Microsoft root is not
  trusted.
- **Report:** a step may define `Get-SqlStep<Name>Report`; each step result
  carries `Report` and `Attention` on every status, also NotApplicable, and
  the log line shows the report. Attention logs a warning but does not count
  as a change, so criterion 3 holds. The lab acceptance script prints the
  report after each step.

First LAB run (2026-12-18, `WP8-Gmsa-v2-EE2D4BF09664`, SQLLabSQL2 reverted
to `WP9-before-SSMS`, SQL2 and RUN1 without a default route): run 1 added
the PCA 2024 certificate and installed SSMS 22.13.2 from the share (exit
3010), the report read "SSMS 22.13.2, required 22.13.2", and the node
restarted. The end-state tests of run 1 and run 2 then failed: the gMSA
services started only two minutes after the restart (NETLOGON 5719 at
boot), and the orchestrator waited only for WinRM. Fix: after a restart
`Restart-SqlInstallNode` also waits for the instance's automatic services
(`Wait-SqlInstallInstanceService`). The run is repeated with the new design.

The second run (`WP8-Gmsa-v2-5AD0288C18D1`, customer share) failed the same
way: `-ArgumentList (, $names), $timeout` wrapped the name list once more,
so the node looked for one joined service name and the wait ended at once.
The third run (`WP8-Gmsa-v3-F481CCCB95A1`, 2026-12-18, same conditions)
passed: run 1 installed SSMS 22.13.2 from `\\SQLLabPSU1\Media\SSMS\22.13.2`
(the customer's share) with the certificate, waited for SQL Server after
the restart, and passed 6 of 6 end-state tests in 11.8 minutes; run 2
changed nothing and reported "SSMS 22.13.2, required 22.13.2". The layout
script ran successfully on SQLLabPSU1 against the same share. Still open in
slice 4: a layout older than the required version stops the run before
setup, and an older SSMS 22 is reported and updated.

User decision 2026-12-18: the layout and root checks apply only to a node
that needs SSMS installed or updated. A current node is not blocked by a
stale share; the ManagementStudio report marks the share for attention.

Old-layout case, passed on LAB 2026-12-18 with `WP8-Gmsa-v3-BCB39E980507`
(customer share `\\SQLLabPSU1\Media\SSMS\22.12.1`, required 22.13.2, no
internet on SQL2 and RUN1): on SQL2 with SSMS 22.13.2 the run succeeded,
changed nothing, passed 6 of 6 end-state tests and reported the share as
older than required (Warning). On SQL2 reverted to `WP9-before-SSMS` (no
SSMS) the run stopped in Prerequisite before any change with "The SSMS
layout ... holds version 22.12.1, older than the required 22.13.2; refresh
it with the layout script ...".

Older-SSMS case, passed on LAB 2026-12-18 under the same conditions:
package A (`WP8-Gmsa-v3-CA12916B3F73`, required 22.12.1, share 22.12.1)
installed SSMS 22.12.1 on the reverted SQL2 (6 of 6 end-state tests,
11.9 minutes). Package B (`WP8-Gmsa-v3-31DE81AA1F8B`, required 22.13.2,
share 22.13.2) found it older than required, and run 1 updated it in its
folder: "Updated SSMS from 22.12.1 to 22.13.2." (6 of 6, 7.7 minutes); the
node then lists only SSMS 22.13.2. Run 2 changed nothing (6 of 6, 0.6
minutes). The report runs after the step, so on that node it shows the
updated version; the "older than the required" report line itself is
covered by unit tests and by the old-layout run above, which used the
same report path. With this, slice 4 and WP9 are done; SQL2 and RUN1 have
their default route back.

Sampler enforces one coverage threshold for the whole module, so a custom
task in `.build/` also checks at least 80 % for merge, validator, and
generator separately (N6).

## Phase 1 acceptance

Phase 1 is accepted when the specification's criteria below pass on LAB:

| Spec criterion | Proof |
| --- | --- |
| 1: Dev standalone default instance with a gMSA installs without manual edits | WP8 run log; passed on LAB 2026-12-17 (`WP8-Gmsa-v1`, after removing stale SPNs left by an earlier test) |
| 2: virtual accounts need no AD object and are not offered for FCI or AG | WP8 run log; WP2 unit test; the install passed on LAB 2026-12-17 (`WP8-Virtual-v2`) |
| 3: second run leaves the nodes unchanged | WP8 second run reports no change; passed on LAB 2026-12-17 for both packages |
| 5: only supported SQL versions appear in step 2 | WP2 unit test with a fixed date |
| 7: installing the app leaves other PSU resources unchanged | WP7 hash comparison of `Repository` by `lab/Test-SqlWizardFeedInstall.ps1`; passed on LAB 2026-12-17 (the `Get-PSU*` export needs an app token, see WP7 above) |
| 8, partly: no generated file contains a secret | WP4 secret scan test; the pipeline validate stage follows in phase 4 |
| 11: the app installs from Azure Artifacts, a file share, and ACR | WP7 install log per feed; file share passed on LAB 2026-12-17 (script and Manage > Modules), ACR and Azure Artifacts passed on LAB 2026-12-17 (script, admin install); results in the WP7 notes above |
| 17: one customer's members see nothing of another customer | WP1 unit tests; WP6 check with two customers |
| Phase 1 addition: SSMS installs from the offline layout and every run reports the SSMS version | WP9 run logs on LAB; passed on LAB 2026-12-18 with no internet on the node and the run host: install, rerun without change, old layout stops a node that needs SSMS, older SSMS updated (`WP8-Gmsa-v3-F481CCCB95A1`, `-BCB39E980507`, `-CA12916B3F73`, `-31DE81AA1F8B`) |

## Risks

| Risk | Effect | Mitigation |
| --- | --- | --- |
| SQLite native library fails to load, or clashes with PSU's own SQLite assemblies | WP1 blocked | Resolved by spike S1 test 1: the bundled library loads in the app's own environment with no other SQLite assembly in the process; fall back to another library behind the same data access layer if a PSU release breaks it |
| NuGet packaging drops the `.universal/` dot folder | PSU installs the module but never registers the app | Resolved by spike S1 test 4: both packaging paths keep `.universal/` and `lib/`; the QA test `tests/QA/package.tests.ps1` (WP7) asserts the `.universal` files, `lib/e_sqlite3.dll`, and every module file in the `.nupkg` after the pack task |
| `New-PSURole` cannot be called from an app, or needs more rights than an app token should hold | Customer roles must be created by hand | Resolved by spike S1 test 3: the admin page calls it with the signed-in administrator's rights and needs no token; it requires the `Strict` API security model, which is the PSU default |
| `New-UDStepper` cannot jump back or save per step as specified | The draft and jump-back rules of the spec's Wizard experience are only partly met | Spike S1 test 2: jump back, skip, and validation work; a label click with `-NonLinear` skips step validation, so WP6 validates the whole definition on **Finish** and before every save; fall back to one page per step with a shared draft |
| SQL Server setup changes its configuration options | Generated packages break | Setup options are built by one function with unit tests; the LAB run catches drift per SQL Server version |
| Typed node facts differ from the real hardware | Wrong computed defaults | The orchestrator recomputes at run time and logs the difference |
| SSMS offline install misses a prerequisite (Visual C++ redistributable, certificates) or cannot update from a UNC layout; Microsoft documents both only for local layouts | WP9 step fails silently or needs a copy of several GB per node | Checked by WP9 slice 1 on LAB (2026-12-18): install and update work from the UNC layout as SYSTEM; the missing intermediate certificate PCA 2024 is carried by the package. Remaining risk: Microsoft signs a later release with another intermediate; the step then reports exit 5003 with the bootstrapper's signature error, and an app update adds the certificate |
| Lab media and license availability | LAB delayed | Evaluation media is enough for the Windows machines; the lab PSU instance uses the free Devolutions developer license, which needs internet access from the PSU host and allows non-production use only |

## See also

- [SQL Install Wizard specification](../spec/sql-install-wizard-spec.md)
- [Phase 2 plan: extend](phase-2-extend-plan.md)
- [Sampler](https://github.com/gaelcolas/Sampler)
- [dbatools `Install-DbaInstance`](https://dbatools.io/Install-DbaInstance/)
