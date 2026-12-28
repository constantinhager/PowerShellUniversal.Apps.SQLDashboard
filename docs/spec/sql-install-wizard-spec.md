# SQL Server Install Wizard specification

This specification describes a PowerShell Universal (PSU) app that guides a
database engineer through a wizard and produces a reviewed, versioned SQL
Server deployment package built on [dbatools](https://dbatools.io). The
wizard covers standalone instances, failover cluster instances, and Always On
availability groups. Later phases publish the package to Azure DevOps or
GitHub so a pipeline can deploy it.

It is written for the people who build, review, and operate the app. Phase 1
implementation has started; every detail below that the code does not cover
yet is a design intent, and items marked **To confirm** need a decision
before implementation starts.

| Field | Value |
| --- | --- |
| Status | Draft 0.15 |
| Date | 2026-12-18 |
| Product | `PowerShellUniversal.Apps.SQLDashboard` |
| Working name | SQL Install Wizard |

## Contents

1. [Goals and non-goals](#goals-and-non-goals)
1. [Decisions taken](#decisions-taken)
1. [Glossary](#glossary)
1. [System context](#system-context)
1. [Users and roles](#users-and-roles)
1. [Wizard experience](#wizard-experience)
1. [High availability topologies](#high-availability-topologies)
1. [Configuration layering](#configuration-layering)
1. [Custom install steps](#custom-install-steps)
1. [Working across team silos](#working-across-team-silos)
1. [Request status and ticket systems](#request-status-and-ticket-systems)
1. [Generated deployment package](#generated-deployment-package)
1. [Architecture](#architecture)
1. [Data model](#data-model)
1. [Data migration to SQL Server](#data-migration-to-sql-server)
1. [Delivery into an existing PSU instance](#delivery-into-an-existing-psu-instance)
1. [Publishing to repositories](#publishing-to-repositories)
1. [Pipeline deployment](#pipeline-deployment)
1. [Security](#security)
1. [Non-functional requirements](#non-functional-requirements)
1. [Delivery phases](#delivery-phases)
1. [Acceptance criteria](#acceptance-criteria)
1. [Open questions](#open-questions)

## Goals and non-goals

### Goals

- **G1:** A guided, validated wizard replaces hand-written install scripts.
- **G2:** The same input always produces the same package content, file for
  file, identified by a content hash.
- **G3:** Environment-specific rules (Dev, Test, Prod, sites, domains) are
  data, not copy-pasted code.
- **G4:** Teams can plug their own install steps in without changing the app.
- **G5:** The wizard designs standalone instances, failover cluster instances
  (FCI), and Always On availability groups (AG).
- **G6:** The output is pipeline-ready: a later phase commits it to a
  repository through a pull request.
- **G7:** No secret ever appears in a generated file, a saved definition, or a
  log.

### Non-goals

- The app does not install SQL Server itself. It generates; a pipeline or an
  operator runs the result.
- No inventory or monitoring of existing instances.
- No Linux or container SQL Server.
- No distributed availability groups in this specification.
- No cross-domain or workgroup clusters; all nodes are in one AD domain.
- No replacement for a full configuration-management platform such as DSC.

## Decisions taken

Answers to the open questions of Drafts 0.1 and 0.2, recorded on
2026-12-10.

| # | Question | Decision |
| --- | --- | --- |
| Q1 | PSU version and license | Always the current PSU release, licensed. No pinning to old PSU versions |
| Q2 | Storage backend | SQLite first; SQL Server or Azure SQL as a later backend behind the same data access layer |
| Q3 | Supported SQL versions | Only versions in Microsoft support; the list is data-driven (see [Supported versions](#supported-versions)) |
| Q4 | Service accounts | gMSA and domain user accounts; gMSA is the default. Virtual accounts for standalone only (see R1) |
| Q5 | Step library sync | No Git sync: the target PSU instance already holds other content. Use module-based delivery (see [Delivery into an existing PSU instance](#delivery-into-an-existing-psu-instance)) |
| Q6 | Pipeline granularity | One pipeline per install definition |
| Q7 | Existing custom steps | None; the step library starts empty with one disabled sample |
| Q8 | Outbound access from PSU to Azure DevOps and GitHub | Allowed |
| Q9 | Clustered deployments | In scope: WSFC, FCI, AG, and AG on FCI |
| Q10 | Module feed | Any PSResourceGet repository: Azure Artifacts, a file share, or Azure Container Registry (ACR) |
| Q11 | PSU topology | Single PSU node; PSU itself uses a SQL Server or Azure SQL backend. SQLite for the app is fine on one node |
| Q12 | Cluster and listener objects in AD | Custom step. Teams work in silos: the SQL team may have no AD rights, so steps support a handoff mode (see [Working across team silos](#working-across-team-silos)) |
| Q13 | Quorum witness | Cloud witness first, disk witness second where a shared disk exists; see Q18 for the fallback |
| Q14 | FCI shared storage | Storage Spaces Direct (S2D) first, iSCSI later |
| Q15 | AG endpoint authentication | Single domain only: Windows authentication with the shared gMSA |
| Q16 | gMSA for FCI | Supported for all offered versions |
| Q17 | Repository name | `Appls` was a typo; the folder and module are `PowerShellUniversal.Apps.SQLDashboard` |
| Q18 | Witness fallback | Cloud witness, then disk witness where a shared disk exists, then file share witness |
| Q19 | AD delegation on a SQL OU | Preferred. Handoff stays as the fallback when delegation is refused or incomplete; status comes back through read-only checks (see [Request status and ticket systems](#request-status-and-ticket-systems)) |
| Q20 | Ticket systems | Yes: built-in ServiceNow and Jira adapters plus a generic REST connector configured with a URL |
| Q21 | Feed type | File share and Azure Artifacts; the module can also come from a Git repository and be copied into the PSU modules directory |
| Q22 | App database | SQLite on the PSU host first; a specified migration script moves the data to a dedicated SQL Server database later |
| R1 | Built-in local accounts | Virtual accounts only (Microsoft best practice), for standalone deployments only; LocalSystem and Network Service are not offered |
| Q23 | Ticket systems per team | Owner teams may share one ticket system or use different ones; connectors map per customer environment and owner team; polling when callbacks are blocked |
| Q24 | Notification | Email first; Microsoft Teams webhook later |
| Q25 | Automatic pipeline start | Never for Prod; optional per profile for Dev |
| Q26 | PSU host without connectivity to the target environment (MSP) | Four verification channels: direct with the `ActiveDirectory` module when reachable, check-only pipeline run, outbound relay, manual result upload (see [Verification channels](#verification-channels)) |
| Q27 | LocalSystem | Not offered; follow best practice with virtual accounts (see R1) |
| Q28 | Self-hosted agents in customer networks reach Azure DevOps or GitHub | Yes; the pipeline channel is the default for MSP customers |
| Q29 | Outbound HTTPS from customer hosts to PSU | Allowed; the relay is available where faster feedback is needed |
| Q30 | PSU roles per customer | Yes; every customer gets its own roles (see [Users and roles](#users-and-roles)) |
| Q31 | Who operates agents and relays | Normally the MSP, but the customer can; setup works for both (see [Channel operators](#channel-operators)) |
| Q32 | Where the package runs | On one run host in the target network that reaches the nodes over WinRM; a pipeline agent takes this place in phase 4 |
| Q33 | Who creates the PSU roles | The app creates the per-customer roles inside PSU, with the signed-in administrator's own rights under PSU's default `Strict` API security model; no app token is stored (see [Users and roles](#users-and-roles)) |
| Q34 | Meaning of deterministic output | Same content hash over all package files, not byte-identical zips (see G2 and N1) |
| Q35 | PowerShell runtime of the app | PowerShell 7 only, in the app's own PSU PowerShell 7 environment `SqlInstallWizard`; neither the PSU integrated environment nor Windows PowerShell 5.1 (see A7) |
| Q36 | SQL Server Management Studio (SSMS) | Opt-in per definition in step 8. SSMS 22 installs from an offline layout on the customer's media share, never from the internet and never inside the package. An administrator keeps the required SSMS version in PSU and sees whether Microsoft's release channel has a newer one. Every run reports the SSMS version on each node and whether it is older than the required version, also when the definition does not choose SSMS (see [Wizard steps](#wizard-steps)) |
| Q37 | Node inventory without line of sight | Results such as the SSMS version reach PSU through the verification channels only: outbound from the customer network, signed, never an inbound connection into it (see [Node inventory](#node-inventory)) |

## Glossary

| Term | Meaning |
| --- | --- |
| Install definition | The saved, versioned answers of one wizard run |
| Topology | Standalone, FCI, AG, or AG on FCI |
| Node | One Windows Server that takes part in a definition |
| WSFC | Windows Server Failover Cluster, the base for FCI and AG |
| FCI | Failover cluster instance: one SQL instance on shared storage |
| AG | Always On availability group: databases replicated across replicas |
| Replica | One SQL instance that hosts a copy of an AG |
| Listener | The virtual network name clients use to reach the AG primary |
| Profile layer | A level of defaults a customer defines, such as Environment, Application, or Site; layers merge in the customer's order |
| Profile | Defaults of one layer, such as Prod in the layer Environment; a definition picks at most one per layer |
| Policy | A rule that locks, limits, requires, or forbids a value |
| Install step | One unit of work in the generated script |
| Built-in step | An install step shipped with the app |
| Custom step | An install step a team adds through the step library |
| Execution mode | How a step runs: `Execute`, `Verify`, or `Handoff` |
| Owner team | The team with the rights to perform a step, such as the AD team |
| Prerequisite request | A handoff: a request plus script for an owner team; the pipeline only verifies the result |
| Ticket connector | An adapter that forwards prerequisite requests to a ticket system and receives status callbacks |
| Built-in account | A local service identity; only virtual accounts such as `NT Service\MSSQLSERVER` are offered |
| Verification channel | How check results reach PSU for an environment: direct, pipeline, relay, or manual upload |
| Verification relay | A scheduled task in a customer network that pulls open check IDs from PSU and posts signed results over outbound HTTPS |
| Attested | A request an owner team marked done without a check result yet; weaker than `Verified` |
| Step library | The versioned catalog of built-in and custom steps |
| Phase | When a step runs: `PreInstall`, `Cluster`, `Install`, `HighAvailability`, `PostInstall`, `Validate` |
| Deployment package | The generated files: script, data, steps, tests, pipeline |
| Content hash | The package identity: SHA-256 over the sorted list of package files and their SHA-256 hashes |
| Run host | The machine that runs a package and reaches the nodes over WinRM; a pipeline agent from phase 4 |
| Node facts | RAM, logical cores, and volumes of a node; entered or looked up, and rechecked at run time |
| Customer | The tenancy boundary of the app; owns profiles, definitions, and PSU roles |
| Publish target | An Azure DevOps or GitHub repository that receives a package |

## System context

The app sits between the engineer and the repositories. It never connects to
the target hosts to change them.

```mermaid
flowchart LR
    eng["Database engineer"]
    appr["Approver"]
    maint["Step library maintainer"]

    subgraph psu["Existing PowerShell Universal instance"]
        app["SQL Install Wizard app<br/>Universal module"]
        db[("SQLite database")]
        vault["PSU secret vault"]
    end

    feed[("Internal PowerShell feed<br/>Azure Artifacts, file share, or ACR")]
    teams["Owner teams<br/>AD, network, cloud"]
    repo[("Azure DevOps or GitHub repository")]
    pipe["Pipeline per definition<br/>Azure Pipelines or GitHub Actions"]
    kv[("Secret store<br/>Key Vault, variable group,<br/>GitHub environment")]
    media[("SQL media share<br/>setup, CU, modules")]
    hosts["Target nodes<br/>standalone or cluster"]

    eng -->|"runs wizard"| app
    appr -->|"reviews pull request"| repo
    maint -->|"publishes step module"| feed
    feed -->|"installs app and steps"| app
    app --> db
    app -->|"token for publish"| vault
    app -->|"download zip or pull request"| repo
    app -->|"prerequisite requests"| teams
    teams -->|"create AD objects, IPs, witness"| hosts
    repo --> pipe
    pipe -->|"reads secrets at run time"| kv
    pipe -->|"PowerShell remoting and dbatools"| hosts
    hosts -->|"reads media"| media
    hosts -.->|"signed check results<br/>via pipeline or relay"| app
```

## Users and roles

| Role | Can do | PSU role mapping |
| --- | --- | --- |
| Reader | View definitions and generated packages | `<Customer>-Reader` |
| Author | Run the wizard, save, generate, download | `<Customer>-Author` |
| Publisher | Author rights plus publish pull requests | `<Customer>-Publisher` |
| Customer admin | Author rights plus change the customer's profile layers, profiles, and their policies, and its software settings when the customer manages its software; optional per customer (decision 2026-12-18) | `<Customer>-Admin` |
| Step maintainer | Enable, deprecate, retire, and turn off the step versions of the customer under **Customer > Steps**, and read its definitions; optional per customer, without it the MSP maintains the steps (decision 2026-12-23) | `<Customer>-StepMaintainer` |
| Owner team member | See and fulfil the prerequisite requests of the own team, mark them done | `<Customer>-OwnerTeam-<Team>` |
| Administrator | Manage customers, the baseline profile and its policies, every customer's profiles, the step library and every customer's steps, version lifecycle, publish targets, ticket connectors | `Administrator` |

Roles are scoped per customer. Every customer environment maps to its own PSU
roles, for example `Contoso-Author` and `Contoso-OwnerTeam-AD`. The app
creates these roles inside PSU when an administrator adds a customer, each
mapped to an identity group; the module also ships a base role,
`SqlWizard-User`, that grants access to the app. A member of a
customer role sees only that customer's definitions, requests, results, and
connectors. MSP staff can hold roles for several customers; only the
`Administrator` role sees all customers.

Approval happens in the repository pull request, not in the app. This keeps
one audit trail and reuses branch policies that already exist.

## Wizard experience

The wizard is one PSU page with its own step bar: all 11 steps as numbered
circles, and the engineer can jump back to any completed step. Every step
validates on **Next**, which stays on the step while it has errors. The
answers persist as a draft on **Next**, **Back**, and **Save draft**, and
**Look up** keeps the node facts it reads at once. While the list of fields
to check shows, leaving a field saves the step and checks it again, so fixed
fields drop out of the list. Step 7 applies only when the topology is not
standalone; in phase 1 steps 7 and 9 show greyed out.

### Wizard flow

```mermaid
stateDiagram-v2
    state "1 Topology and nodes" as Target
    state "2 Version and media" as Media
    state "3 Features and instance" as Features
    state "4 Service accounts and security" as Accounts
    state "5 Storage layout" as Storage
    state "6 Network" as Network
    state "7 High availability" as HA
    state "8 Instance configuration" as Tuning
    state "9 Custom steps" as CustomSteps
    state "10 Review and validate" as Review
    state "11 Generate" as Generate
    state topo <<choice>>

    [*] --> Target: new or cloned definition
    Target --> Media
    Media --> Features
    Features --> Accounts
    Accounts --> Storage
    Storage --> Network
    Network --> topo
    topo --> HA: FCI, AG, or AG on FCI
    topo --> Tuning: standalone
    HA --> Tuning
    Tuning --> CustomSteps
    CustomSteps --> Review
    Review --> Target: edit a step
    Review --> Generate: all checks pass
    Generate --> Download
    Generate --> Publish: phase 4
    Download --> [*]
    Publish --> [*]
```

### Wizard steps

| # | Step | Captures | Backing command |
| --- | --- | --- | --- |
| 1 | Topology and nodes | Topology, node names, environment, site, domain, definition name | `Test-DbaConnection` (reachability hint only) |
| 2 | Version and media | Supported SQL version, edition, media path, CU path, product key reference | `Install-DbaInstance -Version -Path -UpdateSourcePath` |
| 3 | Features and instance | Features, default or named instance, collation | `Install-DbaInstance -Feature -InstanceName -SqlCollation` |
| 4 | Service accounts and security | gMSA (default), domain user, or virtual account (standalone only) per service; auth mode; sysadmin groups | `-EngineCredential -AgentCredential -AdminAccount -AuthenticationMode` |
| 5 | Storage layout | Data, log, TempDB, backup paths; volume checks; shared disks for FCI | `-DataPath -LogPath -TempPath -BackupPath`, `Test-DbaDiskAllocation` |
| 6 | Network | TCP port, firewall rules, TLS certificate, SPN; Check in AD shows which account holds each SPN | `Set-DbaTcpPort`, `Set-DbaNetworkCertificate`, the `Spn` step over LDAP |
| 7 | High availability | Cluster, quorum, FCI network name, AG replicas, listener | See [High availability topologies](#high-availability-topologies) |
| 8 | Instance configuration | Max memory, MAXDOP, cost threshold, TempDB files, power plan, error logs, community tools, SSMS | `Set-DbaMaxMemory`, `Set-DbaMaxDop`, `Set-DbaSpConfigure`, `Set-DbaTempDbConfig`, `Set-DbaPowerPlan`, `Set-DbaErrorLogConfig` |
| 9 | Custom steps | Pick, order, and parameterize steps from the step library | See [Custom install steps](#custom-install-steps) |
| 10 | Review and validate | Policy and topology checks, diff to last version, effective settings grouped by wizard step | Generator dry run |
| 11 | Generate | Save the version, package summary, download or publish | Generator |

Step 8 also offers opt-in tooling: `Install-DbaMaintenanceSolution`,
`Install-DbaWhoIsActive`, and `Install-DbaFirstResponderKit`. For AG
topologies the maintenance jobs are created on every replica. The package
carries the GitHub archive of every chosen tool as `Tools/<Tool>.zip`, so the
run host needs no internet (N5) and the content hash pins the tool version.
An administrator keeps the archives on the **Software** admin page:
download from GitHub on the PSU host, or upload the GitHub download when the
PSU host has no internet; the page accepts only an archive dbatools can
install from. It also shows whether GitHub has a newer version: GitHub stores
the commit id as the comment of a branch archive, and the page compares it
with the head of the branch, asked from the PSU host at most once an hour. An
update is the administrator's choice, so packages never change their tool
version on their own. Step 8 names a chosen tool without an archive, and
Generate stops until it is there.

Step 8 also offers **SQL Server Management Studio** (SSMS 22) on every node,
off by default, as a check box only: where the install files are is not the
author's concern. The install files never leave the customer network and
never enter a package (an offline layout needs about 3 GB). Each customer
keeps an offline layout on a share of its own, which an administrator names
on the **Software** page; the page offers a script per customer that runs on
a computer in the customer network with internet access, downloads the SSMS
bootstrapper from Microsoft, checks its Microsoft signature, and creates or
refreshes the layout in that share (`vs_SSMS.exe --layout <share> --lang
en-US`). Generate writes the share into the package. The install uses
`--noWeb`, so the nodes need no internet (N5). Offline, the installer verifies its signature only
when the node has the intermediate certificate Microsoft Windows Code
Signing PCA 2024, which the layout lacks; the package carries this public
certificate and adds it to the node's intermediate store, while the
Microsoft roots must already be trusted (see the WP9 notes of the phase 1
plan). The package step that does this is `ManagementStudio`.

- **Required version:** an administrator keeps the required SSMS version on
  the **Software** admin page (formerly Tool archives). The page reads the
  current version from Microsoft's release channel manifest
  (`https://aka.ms/ssms/22/release/channel`, field `productDisplayVersion`),
  asked from the PSU host at most once an hour, and shows when it is newer
  than the required version. Taking the newer version is the
  administrator's choice; a PSU host without internet takes a typed version.
  Generate records the required version in the package, so a package keeps
  its version like it keeps its tool archives.
- **Layout check:** before setup the package checks the layout only on a
  node that needs SSMS installed or updated: it reads the version of the
  layout from its channel manifest and stops when the layout is unreadable
  or older than the required version, pointing to the layout script. A node
  that already has the required SSMS is not blocked by a stale share; the
  report marks the share for attention instead. Generate stops when a
  definition installs SSMS and the required version or the customer's share
  is missing.
- **Install and update:** a node without SSMS 22 gets it; an older SSMS 22
  is updated from the layout; an equal or newer one is left alone. Older
  major versions (SSMS 20 and earlier) stay side by side and are reported.
- **Report:** every run reports the SSMS version of each node and whether it
  is older than the required version, also when the definition does not
  choose SSMS; it then changes nothing. Microsoft supports only the newest
  release of SSMS. A step reports facts like this through an optional
  report function: the step result carries the line on every status, and an
  older version is marked for attention without counting as a change, so a
  second run still reports no change.

### Step screens

The screens below are wireframes of one Prod availability group definition,
`PRD-AG01`, walked through from start to finish. Policy-locked fields show a
lock icon and the profile that locked them. Purple badges mark prerequisite
requests handed off to another team. Dark panels preview the generated
configuration and the commands it drives; the phase 1 app leaves the script
preview out, because the review on step 10 shows the effective settings.
Where the text below differs from a wireframe, the text applies.

The app's menu stays open on the left with an icon per entry: Install
definitions (the start page) for everyone, and for administrators an
Administration group with Customers and SQL Server versions. The start and
definitions pages show the menu; the step screens leave it out. A member of
only an owner team role sees **Start** instead of Install definitions, and
the start page shows the open requests of the team with a way to Customer >
Requests (phase 2 WP15).

#### Start page

One card per customer the user may see, with the number of install
definitions, how many are in each status, and the user's permission (Author
or Reader). A click on a card opens the customer's definitions page
(`/definitions/<customer>`): the table of that customer's definitions with
status, open prerequisite requests, and the last generated package, and the
actions to create or clone a definition. Finishing the wizard returns to
that page.

![Start page with one card per customer](images/wizard-00-start.svg)

From phase 2 WP15, the card **Requests for owner teams** follows when a
definition has open requests: tiles count the open, attested, and failed
requests, and a table lists each definition and team with its version, the
requests by status, the age of the oldest open one, and **Open step 10**.
Done requests drop off the card. A member of only an owner team role sees
just this card for the team, with **Open** leading to Customer > Requests.

The definitions page of one customer: search and filters, the table with a
Clone button per saved definition, and + New definition for authors.

![Definitions page of one customer with Clone per row](images/wizard-00-definitions.svg)

#### Step 1: Topology and nodes

Choose the topology, environment, site, and nodes. The right panel shows which
profile layers apply.

![Wizard step 1: topology and nodes](images/wizard-01-topology.svg)

#### Step 2: Version and media

Only versions in Microsoft extended support appear. Media paths point to
internal shares; the product key is a secret reference.

![Wizard step 2: version and media](images/wizard-02-version-media.svg)

#### Step 3: Features and instance

Features, instance name, and collation are entered once and applied to every
node. The collation is chosen from the list SQL Server 2022 offers
(`sys.fn_helpcollations()`), in its exact spelling; the profile editor uses
the same list, so neither a profile nor a definition can carry a name that
setup would reject.

![Wizard step 3: features and instance](images/wizard-03-features-instance.svg)

#### Step 4: Service accounts and security

gMSA is the default. The built-in step `GmsaAccount` (team `AD`, PreInstall,
once for all nodes) checks over LDAP that each gMSA exists and that every node
may retrieve its password, directly or through a group. In `Execute` it
creates a missing gMSA, or adds the missing nodes, with the Active Directory
module of the run host. With a gMSA, step 4 shows the field **gMSA OU**, where
a new gMSA goes; empty means the Managed Service Accounts container. A notice
below it says what happens for the AD team's mode: in `Execute`, the default
when no profile sets one, that the run creates the gMSA and its SPNs and
which rights the run identity needs for that; in `Handoff` the request text
and that the package carries it with `Request-AD.ps1`; in `Verify` that the
run only checks. A customer whose SQL team does everything adds no AD team
and sets no mode: then `GmsaAccount` and `Spn` run in `Execute` with the
deploy identity, and the package carries no requests.

![Wizard step 4: service accounts and security](images/wizard-04-service-accounts.svg)

For a standalone definition, step 4 also offers virtual accounts. Here a Dev
server uses them, so it needs no AD objects at all.

![Wizard step 4: virtual accounts for a standalone server](images/wizard-04-service-accounts-standalone.svg)

#### Step 5: Storage layout

Paths, allocation unit checks, and a per-node volume check.

![Wizard step 5: storage layout](images/wizard-05-storage.svg)

#### Step 6: Network

Port, firewall, TLS, and SPNs. Without AD rights, SPN registration is a
handoff. The `Spn` step 2.0.0 belongs to the team `AD` and runs in
PreInstall: it derives the SPNs from the node name, the domain, the instance,
and the port, `MSSQLSvc/<fqdn>` or `MSSQLSvc/<fqdn>:<instance>` plus
`MSSQLSvc/<fqdn>:<port>`, and reads and writes them over LDAP on the engine
account, so it needs no installed instance.

The SPN table follows the port field as typed, without Next. Its column
**Mode** and a notice below the table say who takes care of the SPNs, by the
mode of the team `AD`: the run registers them (`Execute`, the default, and
always when the customer has no AD team), the package asks the AD team in
requests.md and `Request-AD.ps1` (`Handoff`), or the run only checks that the
engine account holds them (`Verify`). With **Take care of the SPNs** off, the
`Spn` step does not run.

**Check in AD** reads, as the PSU service account, which AD account holds
each SPN the install will register, and changes nothing. An SPN that another
account holds, for example the computer account after an earlier
virtual-account instance, shows as a conflict with the `setspn -D` and
`setspn -S` commands for the AD team. AD refuses a duplicate SPN, and
Kerberos would issue tickets for the holder, so Windows logins to the
instance would fail with "Cannot generate SSPI context". The install's Spn
step therefore stops on such a conflict; it never removes an SPN from another
account. A merely missing SPN, when the run identity lacks the rights, is a
warning that names the setspn commands and setting the team `AD` to `Handoff`:
Windows logins use NTLM until the AD team registers it.

The install's Prerequisite step stops before setup when another program, for
example another instance on the node, already listens on the TCP port. The
app keeps no inventory of existing instances, so this is the first point
where a used port shows.

![Wizard step 6: network](images/wizard-06-network.svg)

#### Step 7: High availability, cluster tab

Cluster name, IP per subnet, and quorum witness. The cluster name object is
pre-staged by the AD team.

![Wizard step 7: cluster tab](images/wizard-07-cluster.svg)

#### Step 7: High availability, availability group tab

Replicas, availability modes, and a live picture of the topology.

![Wizard step 7: availability group tab](images/wizard-07-availability-group.svg)

#### Step 8: Instance configuration

Computed defaults per node, with locked values and a warning that does not
block.

![Wizard step 8: instance configuration](images/wizard-08-configuration.svg)

#### Step 9: Custom steps

Every phase in the order the package runs it. The built-in steps show grey
for orientation, one line each with the lock, the name, and what the step
does; a built-in step of another team shows its team and mode right after
the name, or "Execute · SQL team" when the customer has not added that team. Each custom step the customer has enabled gets a tick box.
A ticked step opens its mode (the step's `ExecutionModes`) and its
parameters, typed by the manifest (text, list, whole number, yes or no), in
place. The order inside a phase comes from the step's `Order`, and a step
that depends on another needs it ticked and running first; a dependency
cycle is refused. A step for another topology shows greyed with the reason.
A definition keeps the step version it pinned: when a newer version is
enabled, a banner offers **Use <version>**, and parameters with the same
name keep their values. A version that is retired or turned off blocks
saving until it is unticked or replaced.
When a chosen profile sets a mode for the step's owner team, the mode shows
read-only with its origin, for example `Handoff` from `Environment Prod`,
and wins over the choice of step 9 (plan P44); a built-in step of another
team shows the mode as a badge. A step that does not offer the profile's
mode blocks saving, and the message names the profile.

![Wizard step 9: custom steps](images/wizard-09-custom-steps.svg)

#### Step 10: Review and validate

Policy and topology checks, the changes since the latest saved version, and
all prerequisite requests with their verification status. The changes show
counts (changed, added, removed) and a table with the saved version and the
draft side by side: one row per setting with a readable label, the changed
cells coloured, and a tag for where the new value comes from (Definition,
Baseline, or a profile such as Environment Prod). A value a chosen profile
sets is compared after the profile applies. The table and the counts hold
only changes that reach the server; a change without effect, such as an own
value that **Use the profile values** removed while the profile's value
still applies, follows in one grey note below the table. A changed custom
step is one row of that table, `Custom step <name>` with its phase and order,
and its version, mode, and parameter values before and after. The effective
settings after the profile merge are grouped by wizard step, one card per step
with a link back to it; the custom steps of step 9 follow card 8 as one
full-width card with a table (phase, step, version, mode, parameters, owner
team), a tag for an added or changed step, a removed one struck through, and
a missing required value in red. When a team runs in `Handoff` or `Verify`,
the section **Requests for owner teams** comes before the settings by wizard
step: one row per request with team, mode, the request and its details, and
the profile that set the mode; a `Verify` row says what the run checks
instead. From phase 2 WP15 each row also shows the status of the stored
request (with its version and, for a done one, who and when) and what the
next package changes: unchanged (it keeps its status), new, replaced (a
stored open request of the same team and step, struck through, is cancelled
for it), or dropped (a stored open request the draft no longer has). **Preview requests.md** shows the file the package will carry as formatted
Markdown, with HTML, images, and script links of custom step templates made
harmless; it is read-only, because the file is part of the hashed package,
so a change belongs in the definition or the step. A note says that the
run stops before any change while a request is open (exit code 2), that
`Install-SqlServer.ps1 -CheckOnly` checks them without installing, and that a
request never blocks saving or generating. Values read as words (for example "Virtual account", "Yes",
"2048 MB"), not as JSON; each node gets a column, a value shared by all nodes
shows once, and a tag names the layer each value comes from.

![Wizard step 10: review and validate](images/wizard-10-review.svg)

#### Step 11: Generate

Saving the draft as the next version, the list of packages with the download
or publish actions, and a summary of the newest package: start script,
definition, node files, steps, tests, file count, and content hash. The
validation results are one line, because a package is written only when every
check passes. When the package carries requests, a notice names them per team
and the files to send, for example "The package holds 2 request(s) for the AD
team: send prerequisites/requests.md and Request-AD.ps1 to them".

![Wizard step 11: generate](images/wizard-11-generate.svg)

### Supported versions

The version list in step 2 is data, not code. Administrators maintain a
lifecycle table with the end of extended support for each SQL Server
version, taken from the
[Microsoft lifecycle pages](https://learn.microsoft.com/lifecycle/products/?products=sql-server).

- Versions past their extended end date are hidden.
- Versions within 12 months of the end date show a warning; a Prod policy may
  forbid them.
- A version also needs support in the pinned dbatools version
  (`Install-DbaInstance -Version` accepts 2017, 2019, 2022, and 2025).

| Version | Last day of extended support | Shown on 2026-12-10 |
| --- | --- | --- |
| SQL Server 2016 | 2026-07-14 | No |
| SQL Server 2017 | 2027-10-12 | Yes, with warning |
| SQL Server 2019 | 2030-01-08 | Yes |
| SQL Server 2022 | 2033-01-11 | Yes |
| SQL Server 2025 | 2036-01-06 | Yes |

The dates are the last supported day in Pacific Time; the lifecycle pages
show the end as the following day at 06:59:59 UTC.

### Service accounts

- **gMSA (default):** the wizard records the account name, for example
  `CONTOSO\sqlprd01$`. The generated script passes it with an empty password,
  as dbatools documents for managed service accounts.
- **Domain user:** the wizard records a secret reference name; the pipeline
  resolves the password at run time.
- A `PreInstall` built-in step runs `Test-ADServiceAccount` on every node so a
  gMSA that a node may not retrieve fails before setup starts.
- For AG and FCI, every node must be allowed to retrieve the gMSA password.
  The review step lists all nodes that must be in the gMSA's
  `PrincipalsAllowedToRetrieveManagedPassword`.
- Creating the gMSA and allowing the nodes to retrieve its password is a
  prerequisite request to the AD team when the SQL team has no AD rights (see
  [Working across team silos](#working-across-team-silos)).
- gMSAs are supported for standalone, FCI, and AG on every offered version.
- **Virtual accounts (standalone only):** `NT Service\MSSQLSERVER` for the
  engine and `NT Service\SQLSERVERAGENT` for the agent. They are the setup
  default and Microsoft's best practice for a standalone server without a
  gMSA: least privilege, no password, network access as the computer
  account. The generator omits `-EngineCredential` and `-AgentCredential`. No
  AD object is needed, and SPNs register under the computer account.
- LocalSystem and Network Service are not offered: they grant more rights
  than SQL Server needs.
- The topology validator hides virtual accounts for FCI, AG, and AG on FCI,
  because every node must run the instance as one domain identity.

### Wizard rules

- **W1:** Values the profile computes (for example, max memory from host RAM)
  show as computed defaults and can be overridden unless a policy locks them.
- **W2:** Passwords are never typed into the wizard. The engineer picks a
  *secret reference name*; the pipeline resolves it at run time.
- **W3:** A definition can be cloned, so a second server or cluster reuses the
  first one's answers. The clone starts as a draft with the answers of the
  latest saved version and as many nodes, but with empty server names and
  node facts; its version 1 is created when the engineer saves it, so no
  version names the source's servers.
- **W4:** Every saved definition gets a new version; nothing is overwritten.
- **W5:** Answers that must match across nodes (version, collation, service
  accounts, paths for AG) are entered once and applied to every node.

## High availability topologies

### Topology choice

| Topology | Use when | Minimum nodes | Shared storage |
| --- | --- | --- | --- |
| Standalone | No HA requirement | 1 | No |
| FCI | Instance-level failover on shared storage | 2 | Yes: S2D first, iSCSI later |
| AG | Database-level failover, readable secondaries | 2 | No |
| AG on FCI | Local FCI plus AG to a second site | 4 | Yes, per FCI |

Edition limits become policies. Standard edition allows a two-node FCI and a
Basic AG (two replicas, one database per AG); the review step blocks an
Enterprise-only design on Standard. FCI on Storage Spaces Direct needs Windows
Server Datacenter on every node; step 1 checks the operating system edition.

### Availability group topology

```mermaid
flowchart TB
    client["Applications"] --> lsn["Listener<br/>AG-PRD01-L, port 1433"]

    subgraph wsfc["WSFC CL-PRD01"]
        n1["SQLPRD01<br/>Primary replica"]
        n2["SQLPRD02<br/>Secondary, synchronous,<br/>automatic failover"]
        n3["SQLPRD03<br/>Secondary, asynchronous,<br/>readable, other site"]
    end

    lsn --> n1
    n1 -->|"endpoint 5022"| n2
    n1 -->|"endpoint 5022"| n3
    wit[("Cloud witness<br/>file share as fallback")] -.- wsfc
```

### Failover cluster instance topology

```mermaid
flowchart TB
    client["Applications"] --> vnn["FCI network name<br/>SQLFCI-PRD01"]

    subgraph wsfc["WSFC CL-PRD02"]
        a["Node SQLPRD11<br/>active owner<br/>local disks"]
        b["Node SQLPRD12<br/>passive owner<br/>local disks"]
        pool[("S2D pool<br/>cluster shared volumes<br/>data and log")]
    end

    vnn --> a
    a --- pool
    b --- pool
    a <-->|"storage network, RDMA"| b
    wit[("Cloud witness<br/>file share as fallback")] -.- wsfc
```

The FCI keeps TempDB on a local volume of each node. With iSCSI (later), the
pool is replaced by iSCSI cluster disks, and a disk witness becomes possible.

### Quorum witness order

The profile offers witness types in this order and skips any type the
topology cannot use:

1. **Cloud witness** (default): an Azure Storage account, reached on port 443
   from every node. The storage account key is a secret reference.
1. **Disk witness**: needs a shared disk visible to all nodes, so it is only
   offered for FCI on iSCSI. It is not available for availability groups,
   which have no shared storage, or for Storage Spaces Direct.
1. **File share witness**: the fallback when neither applies, for example an
   AG or an S2D FCI without Azure access.

### High availability inputs

| Area | Captures | Backing command |
| --- | --- | --- |
| Cluster | Create or reuse WSFC, cluster name, IP per subnet, quorum witness type and target | `Install-WindowsFeature Failover-Clustering`, `Test-Cluster`, `New-Cluster -NoStorage`, `Set-ClusterQuorum` |
| FCI storage (S2D) | Volumes, sizes, resiliency | `Enable-ClusterStorageSpacesDirect`, `New-Volume -FileSystem CSVFS_ReFS` |
| FCI | Network name, IP per subnet, cluster shared volumes, first node, add nodes | `Install-DbaInstance -Configuration @{ ACTION = 'InstallFailoverCluster' }`, then `ACTION = 'AddNode'` |
| AG | Name, cluster type, contained AG (2022 and later), DTC support, backup preference | `New-DbaAvailabilityGroup` |
| Replicas | Role, availability mode, failover mode, readable secondary, seeding mode | `Add-DbaAgReplica`, `Set-DbaAgReplica` |
| Endpoints | Port and encryption; Windows authentication with the shared gMSA | `Enable-DbaAgHadr`, `New-DbaEndpoint`, `Grant-DbaAgPermission` |
| Listener | Name, IP per subnet, port | `Add-DbaAgListener` |
| Databases | Optional initial databases | `Add-DbaAgDatabase` |
| Validation | AG and cluster health after install | `Test-DbaAvailabilityGroup`, `Test-Cluster` |

The generator creates an AG with one `New-DbaAvailabilityGroup` call, which
sets up endpoints, joins secondaries, seeds databases, creates the listener,
and grants permissions. The finer-grained commands in the table serve reruns
and later changes, such as adding a replica.

HA rules:

- **H1:** The cluster name object (CNO) and the listener or FCI computer
  objects (VCO) are pre-staged in Active Directory by a custom step. Where the
  SQL team has no AD rights, that step runs in `Handoff` mode.
- **H2:** Synchronous commit with automatic failover needs at least two
  synchronous replicas in the same site.
- **H3:** A WSFC always has a witness unless a policy explicitly allows
  otherwise; see [Quorum witness order](#quorum-witness-order).
- **H4:** Settings that must be identical on all replicas, such as version,
  collation, and data paths, are validated in the review step.
- **H5:** Each AG replica can carry different instance tuning when the nodes
  differ in hardware; the wizard shows a per-node override grid.
- **H6:** All nodes are members of one AD domain. Cross-domain, workgroup, and
  certificate-based endpoint designs are out of scope.
- **H7:** Virtual accounts are allowed only for standalone
  definitions; see [Service accounts](#service-accounts).

### Multi-node install order

The orchestrator runs node-local phases in parallel and cluster-wide phases
once, in a fixed order.

```mermaid
sequenceDiagram
    participant P as Pipeline job
    participant O as Orchestrator
    participant N1 as Node 1
    participant N2 as Node 2
    participant N3 as Node 3

    P->>O: Run definition
    O->>N1: Verify prerequisite requests, read-only
    par PreInstall on every node
        O->>N1: Prerequisites, gMSA test, custom steps
        O->>N2: Prerequisites, gMSA test, custom steps
        O->>N3: Prerequisites, gMSA test, custom steps
    end
    O->>N1: Cluster phase: create WSFC and witness
    par Install on every node
        O->>N1: Install-DbaInstance
        O->>N2: Install-DbaInstance
        O->>N3: Install-DbaInstance
    end
    O->>N1: HighAvailability: enable HADR, endpoint, create AG
    O->>N2: Join AG as secondary
    O->>N3: Join AG as secondary
    O->>N1: Create listener
    par PostInstall and Validate on every node
        O->>N1: Tuning, custom steps, Pester
        O->>N2: Tuning, custom steps, Pester
        O->>N3: Tuning, custom steps, Pester
    end
    O-->>P: Result and logs
```

For an FCI, the Cluster phase also enables Storage Spaces Direct and creates
the cluster shared volumes. The Install phase then runs
`InstallFailoverCluster` on the first node and `AddNode` on each further node,
one at a time.

## Configuration layering

Environment differences are solved with layered data, not with branches in
code. The generator merges the layers in a fixed order and a later layer wins
unless an earlier layer locked the value. The global baseline holds the
defaults, the install definition and its node overrides come next, and the
chosen profiles come last: what a chosen profile sets always wins, over the
definition and the node as well.

Each customer defines its own profile layers in merge order, for example
Environment (Dev, Test, Prod), Application (ERP, CRM), and Site (a data
center or a domain). A definition picks at most one profile per layer, so
Prod with ERP and Dev with ERP are two definitions that share the ERP
profile. A customer that works with environments only defines one layer.

```mermaid
flowchart TB
    base["Global baseline<br/>company standards"]
    l1["Layer 1 of the customer<br/>for example Environment: Prod"]
    l2["Layer 2 of the customer<br/>for example Application: ERP"]
    ln["Further layers<br/>for example Site: Frankfurt"]
    def["Install definition<br/>topology and shared answers"]
    node["Node overrides<br/>per-node differences"]
    eff["Effective configuration<br/>per node, written to the package"]

    base --> def --> node --> l1 --> l2 --> ln --> eff

    pol{{"Policies<br/>lock, range, required, forbidden"}}
    pol -. "evaluated on every layer" .-> eff
```

| Policy type | Example |
| --- | --- |
| Lock | Prod collation is `Latin1_General_CI_AS` and cannot change |
| Range | Max memory leaves at least 4 GB for the OS |
| Required | Prod AG must have at least two synchronous replicas |
| Forbidden | Mixed-mode authentication is forbidden in Prod |
| Forbidden | SQL Server versions within 12 months of end of support in Prod |

A policy violation blocks **Generate**. The review step lists each violation
with the layer that caused it.

The baseline and every profile store their own rules next to their values
(decision 2026-12-20). **Lock** is a switch on a value the profile sets
itself and keeps exactly that value. **Range** sets a minimum, a maximum,
or both on a whole-number setting; the rule *Memory left for Windows* is a
range on the node's memory minus max server memory. **Required** needs a
value. **Forbidden** names choices, list items, or account types, for
example the mixed authentication mode or the virtual account. A rule may
carry a reason, which the review step shows instead of the message the app
writes. Policies always apply as they are today: the review, saving a
version, and **Generate** check the current rules of the baseline and of the
chosen profiles, also for a version saved before a rule changed. A violation
blocks saving a version and **Generate**; a draft can always be saved. Rules
on the AG replicas and on the support dates of SQL Server versions come
later.

The profile editor shows a **Locked** switch next to each value; while it
is on, a box in the same row takes the reason of the lock. Every other rule of a
setting is its own small box under the value, with its inputs, an optional
reason, and **Remove**; **+ Rule** offers the rules the setting allows.
Step 8 of the editor ends with *Memory left for Windows*, which takes a
minimum. One Save writes the values and the rules. A lock of the baseline
works like a value a chosen profile sets: the wizard shows the field
read-only, and the definition's own value has no effect. A locked field's
tag reads *Locked by* and the layer, with the reason of the lock beside it. Next to a field the wizard shows the other rules that apply, such
as `Rule: 1 to 8 (Environment Prod)`, and greys out forbidden choices.
Step 10 lists every violation with the nodes, the setting, the value and
the layer it comes from, and the rule with its layer and reason.

Every profile, and the baseline, offers every setting of the wizard, plus
the setup media access `mediaMode` (copy to the node, the default, or
CredSSP). The customer's Admin role manages the layers: add one at the end,
rename it, move it up or down, and remove it while it holds no profiles.
Step 1 offers one choice per layer, `(none)` included. A field whose setting
a chosen profile sets is read-only in the wizard and shows the profile's
value, with a lock tag naming the profile next to the field; one line at the
top of the step counts such values. A value the definition stored itself
before stays stored but has no effect; step 1 lists such values as the own
value crossed out, the profile value, and the profile's tag, and **Use the
profile values** removes them from the draft. An own value that only
repeats the profile value changes nothing and is not listed. A saved version
keeps a copy of the baseline and of its profiles' settings, so its package
stays the same when a profile changes later (rule W4); step 10 lists such a
change, and the next saved version picks it up.
Moving a layer changes which profile wins from the next saved version on.
It also adds, renames, and removes profiles; a profile that install
definitions use is not removed, and the message names those definitions so
they can choose another profile first.
Step 10 names the origin of each value, for example `Environment Prod`.

The profile editor shows one card per wizard step and a row per setting: the
label, the input, the value of the baseline, and a one-line explanation.
What the other layers add depends on the profiles a definition chooses, so
the editor does not show it. An empty field leaves the setting to the other
layers; a yes-or-no setting offers Yes, No, and Inherit.

The last card of a customer's profile, **Execution modes per owner team**,
offers Not set, `Execute`, `Verify`, and `Handoff` for each owner team of the
customer, and shows `SQL` fixed at `Execute` (plan P43). Not set leaves the
team to the other chosen profiles; without any, its steps run as `Execute`.
A later layer wins, and a saved version keeps the modes with its copy of the
profiles. The baseline has no modes.

From phase 2 WP16 the card **Verification** follows (plan P51, P24). It sets
how check results reach PSU for the definitions that use the profile: Not
set, **Manual upload**, or **Direct** (plan P23). A later layer wins, and
without any the channel is Manual upload. The channel is an operational
setting: it applies to saved versions at once and is not copied into them.
The profile that sets the channel owns the signing keys of its run hosts,
so each profile such as Environment Prod has its own keys; with Direct the
keys sign only the results of custom steps, which PSU cannot check itself.

With **Direct**, chosen only where the PSU host sees the customer's domain,
the PSU schedule `SQL Install Wizard direct verification` asks AD every 15
minutes, read-only, as the PSU service account, and over LDAP without the
`ActiveDirectory` module, whether the open and attested
requests of the built-in steps are fulfilled: the gMSA exists and every
node may retrieve its password, and the account holds every SPN that no
other account holds. A fulfilled request turns `Verified` (the latest check
wins). Work not done yet is no failure: a request in `Created`, `Sent`, or
`Checking` turns `Checking`, and only a request reported done (`Attested`)
or already `CheckFailed` turns `CheckFailed`. A change enters the request's
timeline as `Direct check`; when AD cannot be asked, the status stays and
step 10 shows the error. **Test AD query** on the card, shown once Direct is
saved, asks the domain of the profile's setting `domain` (or the PSU host's
own) and reads one gMSA with its retrieval principals and one SPN, and names
what failed. Step 10 shows the channel, the profile that sets it, the last
check with who ran it, and the next one, and **Re-run verification** runs
the direct check at once; with Manual upload it shows the `-CheckOnly`
command for the run host and the way to **Upload result**.
The card lists each key with its ID (for example `k-7C2E91`), when and by
whom it was created, when it expires (90 days later), the days left, and the
status Active, Retiring, Expired, or Revoked. The customer's Admin and
`Administrator` create a key with **+ Key** or **Rotate**: the key is shown
once with the command that stores it on the run host (`Set-Secret -Name
SqlWizardResultKey`), and PSU keeps it in its secret vault (setting
`SqlInstallWizard.SigningKey.Vault`, default `Database`), never in the wizard
database; a key the vault does not return is not kept, and the message names
for each vault PSU offers which way of reading worked. **Rotate** lets the older keys retire within 7
days, never after their expiry; **Revoke** refuses a key at once and removes
its secret. From 14 days before an active key expires, while the profile has
no key with more days left, the card and the start page of the customer's
Admin and `Administrator` warn. A profile with a key that is not revoked is
not removed.

The card **Owner teams** at the end of Customer > Profiles lists `SQL`, which
is always there, and the teams the customer added, each with its built-in
steps, its custom steps, and the profiles that set a mode for it (plan P42).
A team that a step names but the customer has not added, or has removed,
shows below the table as a hint with **Add <team>**: without it, the SQL team
runs those steps in `Execute`. The
customer's Admin adds, renames, and removes teams; a name has 1 to 24 letters
or digits and starts with a letter, because it becomes part of a role and of
a script name. A team that a profile sets a mode for is not removed, and the
message names those profiles; renaming a team moves the modes with it.

From WP15 the card has two more columns (plan P49). **Group (role)** shows
the team's Windows group and its PSU role `<Customer>-OwnerTeam-<Team>`, or
that nobody sees the team's requests in the app. **Open requests** counts the
team's requests in `Created`, `Sent`, `Checking`, or `CheckFailed`. The
Admin sets the group when adding the team, with **+ Team** or with **Add
<team>** of the hint, which fills in the name the steps use, or later with
**Edit**, which also renames it; an empty group removes the role. Renaming a team moves its role
to the new name with the same group, and a team with open requests is not
removed. A team's role grants no access to the customer's definitions: it
only shows the team's requests. As with the customer roles, the members also
need `SqlWizard-User` to open the app.

## Custom install steps

Environment-specific work, such as antivirus exclusions, CMDB registration,
backup agent install, pre-staging cluster computer objects, or hardening,
lives in the step library as custom steps. The app treats built-in and custom
steps the same way. The library starts with the sample module
`SqlInstallSteps.Sample`: one harmless step, `MarkerFile`, that writes a text
file on each node. It is enabled for no customer, a step maintainer may enable
it to try the library, and it serves as the template for a team's own module
(plan P37).

### Step anatomy

Steps are shipped in PowerShell modules. Each step is a folder with a manifest
and a script:

```text
SqlInstallSteps.Contoso/             # step module, published to the feed
  SqlInstallSteps.Contoso.psd1
  Steps/
    AvExclusion/
      step.psd1                      # manifest: metadata, parameters, rules
      AvExclusion.ps1                # Test-SqlStepAvExclusion, Set-SqlStepAvExclusion
      README.md
```

The manifest declares:

| Field | Purpose |
| --- | --- |
| `Name`, `Version`, `Owner` | Identity and accountability |
| `Phase` | `PreInstall`, `Cluster`, `Install`, `HighAvailability`, `PostInstall`, or `Validate` |
| `Order` | Position inside the phase |
| `Scope` | `EveryNode`, `FirstNode`, or `Cluster` (runs once) |
| `Topologies` | Topologies the step applies to |
| `Environments` | Where the step may run, for example `Prod`, `Test` |
| `Parameters` | Typed inputs; the wizard renders a form from them |
| `DependsOn` | Steps that must run first |
| `RequiresReboot` | Whether the orchestrator must restart afterwards |
| `Idempotent` | Must be `$true`; the import refuses `$false` |
| `OwnerTeam` | The team that holds the rights, for example `SQL`, `AD`, `Network` |
| `ExecutionModes` | Modes the step supports: `Execute`, `Verify`, `Handoff` |
| `RequestTemplate` | Text for the prerequisite request when run as `Handoff` |

Each script exposes a **Test** function (is the desired state already there?)
and a **Set** function (make it so). The orchestrator calls Set only when Test
returns `$false`, so a rerun is safe. In `Verify` and `Handoff` mode only Test
runs.

The package carries each custom step version that the definition version
pinned. The generator copies it from the step cache, checks it against the
pinned hash, and writes its mode and parameter values as `CustomSteps` into
`Definition.psd1`. While a step runs, its values are in `$Context.Parameters`.
A `FirstNode` or `Cluster` step runs once, on the node with the lowest node
order; when a package has such a step, that node runs to the end before the
other nodes start. In `Verify` mode a missing state fails the step. In
`Handoff` mode the step fails with the filled `RequestTemplate` for the owner
team (`{ComputerName}`, parameter names, and setting names are replaced), and
the next run passes once the team has done it. The generator also checks the
pinned steps against today's step library: a version that was retired or
turned off for the customer since the version was saved stops the package
with an error of step 9. The step script runs on the run host in PowerShell
7.4; a script block it sends to a node with `Invoke-Command` runs there in
Windows PowerShell 5.1 and may use only what 5.1 knows.

### Importing a step module

An administrator registers the sources of step modules: a repository by the
name PSResourceGet knows for the PSU service account, or a folder that holds
`<Module>\<Version>\` or `<Module>\` (for example a working copy of the step
repository). The library lists the stable versions of every module named
`SqlInstallSteps.<Name>` in a source and imports the version the administrator
picks. The import never loads or runs step code (plan P18):

1. The version is copied into a staging folder: `Save-PSResource` only
   downloads and unpacks it, a folder is copied.
2. Every manifest is read with `Import-PowerShellDataFile`, which accepts data
   only. The checks: every field of the table above, allowed values, the step
   name equal to its folder, `Idempotent = $true`, a `RequestTemplate` for
   `Handoff`, typed parameters (`string`, `string[]`, `int`, `bool`), and a
   `DependsOn` that names steps of the module or built-in steps without a
   cycle.
3. Each script is parsed, not run: it may hold function definitions only,
   because the package dot-sources it, and it must define
   `Test-SqlStep<Name>` and `Set-SqlStep<Name>`. PSScriptAnalyzer runs on it:
   an error refuses the version, a warning is shown with it. PSScriptAnalyzer
   must be installed on the PSU host next to the app.
4. The secret scan of the package generator runs over every file; a finding
   refuses the version and names the file and line, never the text.
5. A version that passes is copied into the step cache
   `SqlInstallWizard.Step.CachePath\<Module>\<Version>`, which gets the folder
   ACL of the other data folders. A cached version is never changed, so the
   same version cannot be imported twice; a fix needs a new version.
6. SQLite records the module version with its source and content hash, and
   every step with its manifest and its own hash.

A refused version leaves nothing behind and lists every reason. Importing a
newer version marks the older ones `Deprecated`; an administrator can still
import an older version, which starts as `Deprecated`.

An imported version is available to every customer but enabled for none
(plan P36). For each customer its step maintainer enables a step version,
deprecates it (definitions that use it keep it, new choices are not
offered), or retires it or turns it off again. Retiring or turning off is
refused while the latest saved version of one of the customer's definitions
uses the step, and the message names those definitions.

The page **Administration > Step library** holds both parts. The card
**Sources** lists the sources with the number of versions imported from each;
**Add source** takes a name, the kind, and the repository name or folder, and
**Remove** is refused while versions came from the source. **Find versions**
opens a dialog with the stable versions of the source, each marked `New` or
with its library status, and **Check and import** on a new one. The result
dialog lists every reason of a refused version, grouped by the module and by
step, with the warnings that do not block next to them, and **Copy as text**
for the module's maintainer; for an imported version it lists the steps with
phase, order, scope, and owner team. The card **Imported step modules** shows
each module version with its status, source, import date, user, and hash, and
its steps with the customers that use them. A step opens its details: the
manifest fields, the parameters, the hash, and the README as plain text.
**Retire** takes a module version out of every customer's choices; it is
refused while the latest version of a definition uses one of its steps, and
**Take back** returns a retired version as `Deprecated`.

The page **Customer > Steps** shows the steps of one customer to its step
maintainers and to administrators, one card per step in run order, grouped
by phase. A card names the module, the owner team, the order, and the scope,
and lists the step's versions with their state and the definitions that use
them. When the newest version is off while an older one is enabled, the card
offers **Enable <new>, deprecate <old>** and **Enable <new> only**. **Retire**
and **Turn off** stay disabled while a definition uses the version, and the
tooltip names the definitions.

### Execution order

```mermaid
flowchart LR
    subgraph pre["PreInstall"]
        p1["Prerequisites"]
        p2["gMSA test"]
        p3["Custom: AV exclusions"]
    end
    subgraph clu["Cluster"]
        c1["Create WSFC"]
        c2["Set quorum witness"]
    end
    subgraph ins["Install"]
        i1["Install-DbaInstance"]
        i2["Apply CU"]
    end
    subgraph ha["HighAvailability"]
        h1["Endpoints"]
        h2["Create AG and join"]
        h3["Listener"]
    end
    subgraph post["PostInstall"]
        o1["Memory, MAXDOP, TempDB"]
        o2["Network, TLS, SPN"]
        o3["Custom: register in CMDB"]
    end
    subgraph val["Validate"]
        v1["Pester checks"]
        v2["AG and cluster health"]
    end
    pre --> clu --> ins --> ha --> post --> val
```

The `Cluster` and `HighAvailability` phases are skipped for standalone
definitions.

### Step lifecycle

```mermaid
stateDiagram-v2
    [*] --> Draft: maintainer writes step
    Draft --> Review: pull request in step module repo
    Review --> Draft: changes requested
    Review --> Published: merged, module published to feed
    Published --> Imported: administrator imports version in app
    Imported --> Deprecated: newer version imported
    Deprecated --> Retired: no latest definition version uses it
    Retired --> [*]
```

Definitions pin the step version and hash they used, so regenerating an old
definition reproduces the old package.

## Working across team silos

In many organizations the SQL team cannot create AD objects, register SPNs,
reserve IP addresses, or create Azure resources. The wizard must still
produce a complete, honest plan. Every step therefore has an **owner team**
and an **execution mode**, and the chosen profiles decide the mode per team:
any profile of any layer may set one, the later layer wins, and a team no
profile sets runs as `Execute` (plan P43). The customer's Admin names the
teams on Customer > Profiles; `SQL` is always there and always runs as
`Execute`, because it runs the package.

| Mode | What the package does | Typical use |
| --- | --- | --- |
| `Execute` | Runs Test, then Set when needed | The SQL deploy identity has the rights |
| `Verify` | Runs Test only; fails when the state is missing | Another team guarantees the state |
| `Handoff` | Emits a prerequisite request for the owner team; the pipeline runs Test only and waits | The SQL team has no rights at all |

The same step can run as `Execute` in Dev, where the SQL team owns a lab
domain, and as `Handoff` in Prod.

### Typical handoffs

| Prerequisite | Owner team | Verified with |
| --- | --- | --- |
| gMSA creation and `PrincipalsAllowedToRetrieveManagedPassword` | AD | `GmsaAccount` step: the gMSA exists over LDAP, and its `msDS-GroupMSAMembership` allows every node, directly or through a group |
| Pre-staged CNO for the cluster | AD | Computer object exists and is disabled, cluster account has Full Control |
| Pre-staged VCO for listener or FCI network name | AD | Computer object exists, CNO has Full Control |
| SPN registration | AD | `Spn` step over LDAP; an SPN that another account holds stops the install |
| IP addresses for cluster, listener, FCI | Network | Address reserved and not answering ping |
| DNS records | Network | `Resolve-DnsName` |
| Azure storage account for the cloud witness | Cloud | Secret exists and the blob endpoint answers on 443 |
| Firewall between sites | Network | `Test-NetConnection` on 1433 and 5022 |

### Handoff flow

```mermaid
sequenceDiagram
    actor Eng as SQL engineer
    participant App as Wizard app
    actor AD as AD team
    participant Pipe as Pipeline
    participant N as Target nodes

    Eng->>App: Finish wizard, Prod profile
    App->>App: Steps owned by AD run in Handoff mode
    App-->>Eng: Package plus prerequisites/requests.md and scripts
    Eng->>AD: Send request, for example as a ticket
    AD->>AD: Review and run the provided script
    Pipe->>N: Prerequisites stage, Test only
    alt Any prerequisite missing
        N-->>Pipe: Not fulfilled
        Pipe-->>Eng: Stage fails, nothing changed, list of open requests
    else All fulfilled
        Pipe->>N: Continue with PreInstall and later phases
    end
```

For every team in `Handoff` the package carries `prerequisites/requests.md`,
one section per team with numbered requests in plain language and the
profile that set the mode, and `prerequisites/Request-<Team>.ps1`, plain
commands with `-WhatIf` support that change only what is missing, so the team
can run them twice. The app writes the requests of `GmsaAccount` (one per
gMSA) and `Spn` (one per account) itself, and fills a custom step's
`RequestTemplate` and optional `Request.ps1` template by text substitution
only (plan P18, P46). Neither file holds a time, a user, or the content hash,
because both are part of the hashed content.

The prerequisites stage runs on the run host after the secrets are resolved
and before any node changes. It runs Test of every `Verify` and `Handoff`
step of the phases PreInstall and Validate on every node, over its own WinRM
session, and logs one line per node and step: `Fulfilled`, `Open` with the
request, or `Error`. A `Verify` or `Handoff` step of a later phase still waits
in its place, because its test may need the installed instance (plan P45).
While a request is open the run changes nothing and `Install-SqlServer.ps1`
exits with code 2; a check that fails with an error exits with 1. `-WhatIf`
reports open requests and goes on with the preview. `-CheckOnly` runs only
the stage and writes `results/prerequisites-<run id>.json` with the
definition, version, content hash, time, and each result.

Design rules:

- **S1:** A handoff never blocks **Generate**; it blocks only the pipeline's
  Prerequisites stage, which changes nothing.
- **S2:** Each request contains a plain-language description, the exact
  objects and values, and an optional script the owner team can review and
  run with its own rights. The SQL team never receives AD credentials.
- **S3:** The app re-runs the read-only checks on a schedule and on demand,
  and shows each request's status on the start page, in step 10, and on the
  owner team page. See
  [Request status and ticket systems](#request-status-and-ticket-systems).
- **S4:** Delegation is the preferred setup. The AD team grants the SQL deploy
  identity *Create Computer objects* on a dedicated SQL OU and *Validated
  write to service principal name* on the gMSAs, and the profile switches
  those steps to `Execute`.
- **S5:** Handoff stays available as the fallback. When delegation is refused,
  is only partial (for example SPNs but not computer objects), or fails at run
  time with an access error, the profile switches the affected steps to
  `Handoff`. A step that fails with *access denied* in `Execute` mode reports
  that switching to `Handoff` would solve it.

## Request status and ticket systems

### Where the status comes from

The status of a prerequisite request comes from a **signed result of its
read-only check**. A closed ticket or a click on **Mark done** only asks for
the check to run sooner. Without any check result, **Mark done** sets the
weaker status `Attested`, and the pipeline prerequisites job remains the
final gate before any change.

| Signal | What it does |
| --- | --- |
| Scheduled check | Every 15 minutes the app asks the environment's verification channel to check all open requests |
| Ticket callback | The ticket system calls the PSU API when the ticket changes; a resolved ticket triggers an immediate check |
| Mark done | An owner team member clicks **Mark done**; this triggers a check, or sets `Attested` when the channel is manual |
| Re-run verification | The SQL engineer triggers all checks from step 10 or the start page |
| Result upload | Someone uploads a signed result file on the owner team page |

### Verification channels

PSU often cannot reach the target environment, for example when a managed
service provider (MSP) runs PSU for several customers. The checks must then
run **inside** the customer environment, and only their results travel to
PSU. Each site or customer profile picks one channel:

```mermaid
flowchart LR
    subgraph msp["MSP network"]
        psu["PSU host<br/>request tracker"]
    end
    subgraph devops["Azure DevOps or GitHub"]
        run["Check-only pipeline run<br/>results artifact"]
    end
    subgraph cust["Customer network"]
        ag["Self-hosted agent"]
        relay["Verification relay<br/>scheduled task"]
        ad[("Active Directory,<br/>DNS, nodes")]
        eng["Engineer or owner team"]
    end

    psu -->|"1 Direct: AD module,<br/>only with line of sight"| ad
    psu -->|"2 Pipeline: queue run,<br/>read artifact"| run
    run --> ag
    ag -->|"read-only checks"| ad
    relay -->|"3 Relay: pull IDs, post results,<br/>outbound HTTPS only"| psu
    relay -->|"read-only checks"| ad
    eng -->|"4 Manual: upload signed<br/>result file"| psu
```

| Channel | Needs | Latency | Recommended when |
| --- | --- | --- | --- |
| Direct | PSU host reaches the domain over LDAP | Seconds | PSU sits inside the target environment |
| Pipeline | Self-hosted agent in the customer network, which the deployment needs anyway | Minutes | Default for MSP customers: no new firewall rule |
| Relay | Outbound HTTPS from one customer host to PSU | Poll interval, 5 minutes | Faster feedback is needed and outbound HTTPS is allowed |
| Manual upload | Nothing | Human speed | Air-gapped environments |

How each channel works:

- **Direct:** the request tracker runs the check functions on the PSU host,
  reading AD over LDAP with a read-only identity. Node checks,
  such as `Test-ADServiceAccount`, still run in the pipeline.
- **Pipeline:** PSU queues a run of the definition's pipeline with the
  parameter `checkOnly`, through the Azure DevOps or GitHub API that PSU can
  already reach. The self-hosted agent runs `Test-Prerequisites.ps1` and
  publishes `prerequisite-results.json` as a signed artifact; PSU downloads
  and validates it. The run changes nothing and needs no approval.
- **Relay:** a scheduled task on a customer host, for example the agent
  machine, runs as a read-only gMSA. It pulls the open request IDs for its
  environment from the PSU API, runs the matching checks from the
  hash-verified package it already holds, and posts signed results back.
  PSU never sends code, only request IDs.
- **Manual upload:** someone runs `Test-Prerequisites.ps1 -OutFile` in the
  customer network and uploads the signed result file on the owner team page.
  In phase 2 the run host runs `Install-SqlServer.ps1 -CheckOnly`, which signs
  the result with the key in `SqlWizardResultKey`, and **Upload result** on
  Customer > Requests takes the file (WP16 slice 2). The result names each
  request by its key (team, step, and objects), because the package is hashed
  before PSU stores its requests (plan P52); the package lists the keys in
  `prerequisites/requests.json`. The run host stores the key as PSU showed
  it, `<key ID>:<key>`, so the result names its key ID. The file holds a
  `body` and `signature`, `HMACSHA256:` and the HMAC-SHA256 of the exact text
  of the body. PSU accepts it only when all of these hold, and otherwise
  changes nothing and lists each check: a result file of `-CheckOnly`; the
  content hash of a generated package of a definition whose requests the
  uploader sees (P53); a signature of a key of the profile that sets the
  channel (Manual, or Direct for custom steps) for that version; a key
  neither expired nor revoked; a
  nonce not seen before; collected within the last 24 hours; and requests
  of that definition. An accepted result is kept with its nonce. Each
  request it names gets an event with the run host, the key, and the
  uploader: Fulfilled sets `Verified`, also after `Attested` (P54); Open
  sets `Checking` while nobody reported the work done (`Created`, `Sent`,
  `Checking`) and `CheckFailed` after `Attested`, `Verified`, or
  `CheckFailed`; a cancelled request, a request with
  a later check, and an outcome Error or NotChecked keep their status.

Result payload and signature rules:

- **V1:** A result names the definition, package hash, request ID, check
  name, outcome, observed values, collector identity, timestamp, and a nonce.
- **V2:** Results are signed with an HMAC key per environment and channel.
  The key lives in the customer secret store (pipeline variable group or
  relay host) and in the PSU vault, and is rotated every 90 days. The admin
  page shows when each key was created and when it expires, and warns from
  14 days before the expiry; a key past its expiry signs nothing that PSU
  accepts (decision 2026-12-18).
- **V3:** PSU rejects results with a bad signature, an unknown package hash,
  a request ID from another environment, a reused nonce, or a timestamp older
  than 24 hours.
- **V4:** Results contain object names and states only, never a secret.
- **V5:** The channels never change the target environment; every check is
  read-only.

### Node inventory

A package run collects an inventory of each node: the SSMS version and
whether it is older than the required version, the optional tool versions,
and the SQL Server build. PSU often cannot reach the nodes, so the inventory
travels like a check result: as a signed result file (V1 to V5) that the
run writes, uploaded by hand on the owner team page (phase 2), published by
the pipeline as an artifact (phase 4), or posted by the relay (phase 5).
The relay then also posts the inventory on a schedule between runs, so PSU
notices an SSMS that fell behind without a new install. Phase 2 writes the
file `results\inventory-<run id>.json` (format `SqlWizardInventory/1`) at
the end of every run that is not a preview, `-CheckOnly` included, and PSU
shows the newest inventory of each node on Customer > Inventory with its
SSMS flag against the version required today, and flags an inventory older than 30 days (plan P55, P56, P58). Every route is
outbound from the customer network:

- The relay and the pipeline agent open HTTPS connections out; nothing
  connects into the customer network, and PSU never sends code.
- Only the relay API of PSU is published to the internet, behind a reverse
  proxy with TLS; the app pages stay internal. A result is accepted only
  with the environment's HMAC signature from the registration (O1 to O3).
- Where the MSP publishes no PSU endpoint at all, a message broker that
  both sides reach outbound, such as an Azure Service Bus queue, carries
  the results instead. Phase 5 decides between the two per MSP.

### Channel operators

Agents and relays in a customer network are normally operated by the MSP,
but the customer can operate them too. The setup therefore needs no MSP
access to the customer network:

- **O1:** **Download relay setup** produces a self-contained bundle: the relay
  script, a README, the PSU URL, and a one-time **registration token**. No
  signing key is ever sent by email or ticket.
- **O2:** On first start the relay presents the registration token over
  HTTPS. PSU checks it (valid for 24 hours, single use, bound to one customer
  environment) and returns the signing key once; PSU stores it in its vault,
  and the relay stores it in the local secret store of its host.
- **O3:** Key rotation repeats the registration with a new token, so whoever
  operates the relay can rotate without the other party.
- **O4:** The pipeline channel uses the same token flow for the key stored in
  the customer's pipeline variable group or GitHub environment.
- **O5:** Each environment records its operator (MSP or customer) and an
  operator contact. A missed relay heartbeat or a failing check-only run
  notifies that contact by email.
- **O6:** The relay runs as a read-only gMSA in the customer domain; creating
  that gMSA is itself a prerequisite request to the customer's AD team.

![Admin page with verification channels per customer environment](images/admin-verification-channels.svg)

### Request lifecycle

```mermaid
stateDiagram-v2
    [*] --> Created: wizard, Handoff mode
    Created --> Sent: forwarded to ticket system or downloaded
    Sent --> TicketOpen: ticket system confirms
    TicketOpen --> Checking: ticket resolved, Mark done, or schedule
    Sent --> Checking: Mark done or schedule
    Checking --> Verified: signed check result passes
    Attested --> CheckFailed: check fails after Mark done
    Checking --> Attested: Mark done, manual channel, no result yet
    Attested --> Verified: signed result arrives
    CheckFailed --> TicketOpen: ticket reopened, owner team notified
    Verified --> [*]
    Created --> Cancelled: definition changed
    Cancelled --> [*]
```

When every request of a definition is `Verified` or `Attested`, the app emails
the SQL engineer; a Microsoft Teams webhook follows later. The pipeline does
not start automatically for Prod, where approvals remain. For Dev, a profile
setting can start it automatically. `Attested` requests are listed in the
email, because the pipeline prerequisites job checks them first. A changed
definition version cancels requests that are no longer needed and creates new
ones.

### Owner team page

Owner teams see only their own requests, with the ticket, the last check, and
a timeline. They download the request script, open the ticket, upload a
signed check result, or mark the request done.

In phase 2 the page is **Customer > Requests**. The card **Owner teams** sets
each team's identity group, which creates the PSU role
`<Customer>-OwnerTeam-<Team>`; a member of only that role sees **Start** and
this page with the team's requests of its customer, filtered as open, done,
cancelled, or all. A request opens in place with what the team does, the
step and the profile that set the mode, and the timeline, with **Download
Request-<Team>.ps1** (the team's open requests of that definition version as
one script) and **Mark done** with an optional note. Members of the team, the
customer's Admin, and `Administrator` may mark a request done; until a
verification channel exists (phase 2 WP16), that sets `Attested`. The
customer's Reader, Author, and Admin see every team's requests on the same
page, in step 10, and on the start page.

A request is created when a package is generated, because the package
carries it: `Created` and `Sent` follow at once. A package of a newer version
carries over a request it still has, by team, step, and objects, with its
status and timeline; it cancels the requests it no longer has and creates the
new ones. `Verified` requests are never cancelled. Done requests (`Verified`,
`Attested`) stay with the version that last carried them, and a request of a
newer version is left alone when an older version is generated again.

The menu entry **Requests** under **Customer** shows the number of open
requests the user sees; a member of only an owner team role gets the
**Customer** group with this entry alone. A request in the table shows its
first details as a summary; opened, it lists each detail as a row, the step,
and the timeline, oldest first. The download records an event on every
request in the script. **Upload result** follows with the verification
channels (phase 2 WP16).

![Owner team page with prerequisite requests and a timeline](images/requests-owner-team.svg)

### Ticket connectors

A ticket connector forwards a request to a ticket system and receives its
status back. A connector is mapped per customer environment and owner team.
Teams can share one ticket system or use different ones: the AD team of one
customer can use ServiceNow while its network team uses Jira, and another
customer can use its own system entirely.

| Connector | Configuration |
| --- | --- |
| ServiceNow | Built-in adapter: instance URL, table, assignment group, credential reference |
| Jira | Built-in adapter: site URL, project, issue type, credential reference |
| Generic REST | Endpoint URL, method, authentication by secret reference, JSON payload template, JSON paths for ticket ID and URL in the reply |
| Manual | No ticket system: the request is downloaded and sent by hand |

Connectors are adapters inside PowerShell modules, like custom steps, so a new
ticket system plugs in without an app change. An adapter implements three
operations: **Send** a request, **Get** a ticket's status, and **Parse** an
inbound callback.

![Admin page for a generic REST ticket connector](images/admin-ticket-connector.svg)

```mermaid
sequenceDiagram
    participant App as Wizard app
    participant Con as Ticket connector
    participant TS as Ticket system
    actor Team as Owner team
    participant API as PSU API endpoint
    participant Chk as Read-only check

    App->>Con: Send request
    Con->>TS: POST payload from template
    TS-->>Con: Ticket ID and URL
    Con-->>App: Status Sent, ticket stored
    Team->>TS: Work and resolve ticket
    TS->>API: Callback with HMAC signature
    API->>API: Validate signature, map status
    API->>Chk: Run check for this request
    alt Check passes
        Chk-->>App: Verified
    else Check fails
        Chk-->>App: Check failed
        App->>Con: Reopen ticket with the failure reason
    end
```

Connector rules:

- **T1:** Outbound URLs must match an administrator-maintained allow-list.
- **T2:** Credentials for ticket systems and the callback HMAC key are secret
  references in the PSU vault.
- **T3:** Inbound callbacks without a valid signature are rejected and logged.
- **T4:** Payloads contain the request text and object names only, never a
  secret.
- **T5:** Systems that cannot call back are polled with the adapter's **Get**
  operation on the check schedule.

## Generated deployment package

The generator writes a package, not a single monolithic script. Code is
generic; everything that differs between nodes is data.

```text
<definition-name>/
  Install-SqlServer.ps1            # orchestrator, identical for all definitions
  config/
    topology.psd1                  # topology, cluster, AG, listener
    <node>.psd1                    # effective configuration per node, no secrets
  prerequisites/
    requests.md                    # handoff requests per owner team
    Request-*.ps1                  # optional scripts for owner teams
    Test-Prerequisites.ps1         # read-only checks for the pipeline
  steps/                           # copied, pinned versions of used steps
  tests/
    SqlServer.Tests.ps1            # Pester checks of the end state
    HighAvailability.Tests.ps1     # cluster and AG checks, when used
  pipelines/
    azure-pipelines.yml            # Azure DevOps
    deploy-sql.yml                 # GitHub Actions
  RequiredModules.psd1             # pinned dbatools and Pester versions
  manifest.json                    # definition id, version, hashes, generator
  README.md                        # how to run by hand and through a pipeline
```

### Orchestrator behavior

- Runs on one run host and reaches every node over WinRM (Q32).
- Imports the pinned dbatools version and fails fast when it is missing.
- Runs phases in order; node-local phases in parallel, one job and session
  per node, cluster-wide phases once.
- Copies setup and CU media to each node over the WinRM session and checks
  their hashes, so no second hop and no CredSSP is needed by default.
- Resolves secret reference names at run time into in-memory credentials;
  never writes them to disk or logs.
- Recomputes computed defaults, such as max memory, from the node's real
  hardware; explicit overrides stay as entered.
- Logs every step with `Start-Transcript` plus a structured JSON log per node
  on the run host, and scans both logs for secret patterns at the end.
- Supports `-WhatIf` to list what would change.
- Handles reboots: writes a checkpoint per node, restarts the node, waits for
  WinRM, and resumes from the next step.
- Runs the prerequisites stage before any change and exits with code 2 while
  an owner team's request is open; `-CheckOnly` runs only that stage (see
  [Handoff flow](#handoff-flow)).
- Exits non-zero on the first failed step so the pipeline stops.

### Generation sequence

```mermaid
sequenceDiagram
    actor Eng as Engineer
    participant UI as Wizard app
    participant Gen as Generator
    participant Lib as Step library
    participant Store as SQLite store

    Eng->>UI: Finish step 10
    UI->>Gen: Generate definition version
    Gen->>Store: Load definition, profiles, lifecycle
    Gen->>Lib: Resolve pinned step versions
    Gen->>Gen: Merge layers and evaluate policies
    alt Policy violation
        Gen-->>UI: Violations
        UI-->>Eng: Show blocked fields
    else Valid
        Gen->>Gen: Render files from templates
        Gen->>Gen: Parse rendered files, scan for secrets
        Gen->>Store: Save package and hashes
        Gen-->>UI: Package ready
        UI-->>Eng: Download zip or publish
    end
```

## Architecture

```mermaid
flowchart TB
    subgraph ui["Presentation: PSU app"]
        w["Wizard pages<br/>New-UDStepper"]
        l["Definition list and history"]
        o["Owner team page"]
        a["Admin pages<br/>profiles, policies, lifecycle,<br/>step import, targets, connectors"]
        api["PSU API endpoints<br/>ticket callbacks, relay results"]
        sch["PSU schedule<br/>request checks, backups"]
    end

    subgraph core["Core: PowerShell module"]
        m["Merge and policy engine"]
        t["Topology validator"]
        g["Package generator"]
        v["Validators<br/>schema, AST, PSScriptAnalyzer"]
        rt["Request tracker<br/>read-only checks"]
        tc["Ticket connectors<br/>ServiceNow, Jira, generic REST"]
        p["Publisher<br/>Azure DevOps and GitHub adapters"]
        dal["Data access layer"]
    end

    subgraph data["Data"]
        sq[("SQLite on the PSU host<br/>later SQL Server")]
        sc[("Step cache<br/>imported step files")]
    end

    ui --> core
    m --> dal
    t --> dal
    g --> dal
    g --> sc
    g --> v
    rt --> dal
    rt --> tc
    p --> dal
    dal --> sq
```

Design rules:

- **A1:** All logic lives in a testable PowerShell module. The PSU app is a
  thin UI that calls module functions; it can be replaced or scripted.
- **A2:** Templates render the package. The generator does not build script
  text by string concatenation.
- **A3:** The publisher is an interface with one adapter per platform, so
  another platform needs no change to the generator.
- **A4:** All storage goes through one data access layer with a SQLite and,
  later, a SQL Server or Azure SQL implementation. Schema changes are
  versioned migrations. The PSU instance is a single node, so SQLite is not
  shared across nodes. The later backend is a dedicated database, never the
  PSU system database.
- **A5:** The SQLite file lives on the PSU host outside the module folder, for
  example `%ProgramData%\SqlInstallWizard\wizard.db`, so app upgrades never
  touch data. A PSU scheduled script backs it up daily with `VACUUM INTO`.
  Generated packages and backups live under the same folder with the same
  ACL: the PSU service account and administrators only.
- **A6:** The data access layer checks the caller's customer on every read
  and every write, including access by ID, so a guessed ID of another
  customer returns nothing.
- **A7:** The module and the app need PowerShell 7. The module ships its own
  PSU environment, `SqlInstallWizard`, of type PowerShell 7 in
  `.universal/environments.ps1`, and the app's `New-PSUApp` registration
  names it. PSU runs it in a separate host process with the PowerShell 7
  SDK of the PSU release, not the installed `pwsh.exe`, so the module's
  assemblies, such as `Microsoft.Data.Sqlite`, load neither in the PSU server
  process nor next to other apps. Windows PowerShell 5.1 and the PSU
  integrated environment are not supported.

## Data model

```mermaid
erDiagram
    CUSTOMER ||--o{ PROFILE_LAYER : "defines in order"
    CUSTOMER ||--o{ INSTALL_DEFINITION : owns
    CUSTOMER ||--|{ CUSTOMER_ROLE : "grants access through"
    PROFILE_LAYER ||--o{ PROFILE : holds
    BASELINE_PROFILE ||--o{ PROFILE : "refined by"
    INSTALL_DEFINITION ||--o{ DEFINITION_DRAFT : "edited as"
    PROFILE ||--o{ POLICY : "defines (stored with the profile)"
    INSTALL_DEFINITION ||--o{ DEFINITION_PROFILE : "chooses one per layer"
    DEFINITION_PROFILE }o--|| PROFILE : uses
    INSTALL_DEFINITION ||--|{ DEFINITION_VERSION : has
    DEFINITION_VERSION ||--|{ NODE : contains
    DEFINITION_VERSION ||--o| CLUSTER : "may define"
    CLUSTER ||--o{ AVAILABILITY_GROUP : hosts
    AVAILABILITY_GROUP ||--|{ REPLICA : has
    REPLICA }o--|| NODE : "runs on"
    AVAILABILITY_GROUP ||--o| LISTENER : exposes
    DEFINITION_VERSION ||--o{ STEP_SELECTION : includes
    DEFINITION_VERSION ||--o{ PREREQUISITE_REQUEST : raises
    STEP_SELECTION ||--o| PREREQUISITE_REQUEST : "hands off"
    PREREQUISITE_REQUEST }o--|| OWNER_TEAM : "assigned to"
    OWNER_TEAM }o--o| TICKET_CONNECTOR : uses
    PROFILE ||--o| VERIFICATION_CHANNEL : "verified through"
    PREREQUISITE_REQUEST ||--o{ CHECK_RESULT : "proven by"
    VERIFICATION_CHANNEL ||--o{ CHECK_RESULT : delivers
    PREREQUISITE_REQUEST ||--o{ REQUEST_EVENT : logs
    STEP_SELECTION }o--|| STEP_VERSION : pins
    STEP_SOURCE ||--o{ STEP_MODULE_VERSION : provides
    STEP_MODULE_VERSION ||--|{ STEP_VERSION : contains
    CUSTOMER ||--o{ CUSTOMER_STEP : enables
    CUSTOMER_STEP }o--|| STEP_VERSION : "sets the state of"
    DEFINITION_VERSION ||--o{ PACKAGE : produces
    PACKAGE ||--o{ PUBLICATION : "published as"
    PUBLICATION }o--|| PUBLISH_TARGET : targets
    SQL_VERSION ||--o{ DEFINITION_VERSION : "chosen by"

    INSTALL_DEFINITION {
        guid Id
        string Name
        string Owner
    }
    PREREQUISITE_REQUEST {
        string Status
        string TicketId
        string TicketUrl
        datetime LastCheckedAt
    }
    OWNER_TEAM {
        string Name
        string PsuRole
    }
    TICKET_CONNECTOR {
        string Type
        string EndpointUrl
        string SecretName
        json PayloadTemplate
    }
    REQUEST_EVENT {
        datetime At
        string Source
        string Message
    }
    VERIFICATION_CHANNEL {
        string Type
        string KeySecretName
        string Operator
        string OperatorContact
        datetime LastHeartbeat
    }
    CHECK_RESULT {
        string Outcome
        string PackageHash
        string Nonce
        datetime CollectedAt
    }
    DEFINITION_VERSION {
        int Version
        string Topology
        datetime CreatedAt
        string CreatedBy
        json Answers
        json Layers
    }
    NODE {
        string ComputerName
        int Order
        int MemoryGB
        int LogicalCores
        json Volumes
        json Overrides
    }
    CUSTOMER {
        string Name
    }
    CUSTOMER_ROLE {
        string RoleName
        string Permission
        string IdentityGroup
    }
    DEFINITION_DRAFT {
        string User
        json Answers
        datetime UpdatedAt
    }
    CLUSTER {
        string Name
        string WitnessType
    }
    AVAILABILITY_GROUP {
        string Name
        string ClusterType
        bool Contained
    }
    REPLICA {
        string AvailabilityMode
        string FailoverMode
        string SeedingMode
    }
    LISTENER {
        string Name
        int Port
    }
    SQL_VERSION {
        string Version
        date ExtendedEnd
    }
    STEP_MODULE_VERSION {
        string ModuleName
        string Version
        string Hash
        string Status
    }
    STEP_VERSION {
        string Name
        string Version
        string Phase
        json Manifest
        string Hash
    }
    CUSTOMER_STEP {
        string State
    }
    PACKAGE {
        string ContentHash
        string GeneratorVersion
    }
    PUBLICATION {
        string Branch
        string PullRequestUrl
        string Status
    }
    PUBLISH_TARGET {
        string Platform
        string Organization
        string Repository
        string SecretName
    }
```

## Data migration to SQL Server

The app starts with SQLite on the PSU host. A migration script, specified
here and built in phase 5, moves all data to a dedicated SQL Server database
later. It is not written yet.

```mermaid
flowchart TB
    s0["1 Pre-checks<br/>target reachable, empty or<br/>same schema version"]
    s1["2 Maintenance mode<br/>wizard read-only,<br/>schedules paused"]
    s2["3 Backup SQLite<br/>VACUUM INTO, keep file"]
    s3["4 Create schema<br/>same versioned migrations<br/>on SQL Server"]
    s4["5 Copy tables<br/>parent before child,<br/>keys preserved, batches"]
    s5["6 Verify<br/>row counts and checksums<br/>per table"]
    s6["7 Switch backend<br/>connection setting,<br/>leave maintenance mode"]
    s0 --> s1 --> s2 --> s3 --> s4 --> s5 --> s6
    s5 -->|"mismatch"| rb["Rollback<br/>stay on SQLite,<br/>keep target for analysis"]
```

Migration script requirements:

- **M1:** One script, for example `Move-SqlWizardData.ps1`, shipped in the app
  module, with `-WhatIf` that reports row counts per table and the planned
  order without writing.
- **M2:** It uses the same versioned schema migrations as the data access
  layer, so both backends have the same schema version before copying.
- **M3:** It copies tables in dependency order and preserves primary keys
  and timestamps, in batches, so large step caches and event logs fit.
- **M4:** It is restartable: a table that is already complete is skipped;
  a partial table is truncated and copied again.
- **M5:** It verifies row counts and a per-table checksum and refuses to
  switch the backend on any mismatch.
- **M6:** The SQLite file stays untouched and is kept as the rollback for at
  least 30 days. Rollback is switching the connection setting back.
- **M7:** The target is a dedicated database, for example `SqlInstallWizard`,
  on the SQL Server or Azure SQL that also hosts the PSU database. The app
  uses its own login or Entra ID identity with rights on that database only.
- **M8:** Files in the step cache stay on disk; only their metadata and
  hashes move.

## Delivery into an existing PSU instance

The target PSU instance already has other apps, scripts, and data. PSU Git
sync would take over the whole repository, and a PSU *Deployment* resets the
entire instance configuration when applied. Neither is safe here.

The app is therefore shipped as a **Universal module**: a PowerShell module
with a `.universal` folder. PSU loads apps, scripts, and endpoints from that
folder automatically, adds them as read-only resources, and leaves everything
else in the instance untouched. Removing the module removes only its
resources. The customer roles the app created and the data folder stay,
because they hold the administrators' work; the removal guide in the README
lists them (decision 2026-12-17).

```mermaid
flowchart LR
    subgraph src["Source repositories"]
        r1["App repository<br/>this project"]
        r2["Step module repositories"]
    end
    subgraph ci["Build pipelines"]
        b1["Build, test, sign"]
    end
    feed[("Internal PowerShell feed<br/>file share or Azure Artifacts")]
    subgraph psu["Existing PSU instance"]
        mod["App module<br/>Repository\Modules<br/>read-only resources"]
        imp["Admin page: import step version"]
        other["Other apps and scripts<br/>unchanged"]
    end
    agent["Pipeline job on the PSU host<br/>copy from Git checkout"]

    r1 --> b1
    r2 --> b1
    b1 -->|"Publish-PSResource"| feed
    feed -->|"Save-PSResource into<br/>Repository\Modules"| mod
    feed -->|"Find-PSResource and<br/>Save-PSResource"| imp
    r1 -->|"Git option"| agent
    agent -->|"copy to Repository\Modules\<br/>name\version"| mod
    r2 -->|"Git option: folder source"| imp
```

- **App upgrade:** install the new module version through
  **Manage > Modules** or `Save-PSResource -Path` into `Repository\Modules`
  (`Install-PSResource` cannot choose that folder), then restart PSU; data in
  SQLite is untouched
  and migrated on first start.
- **Step library:** step maintainers publish step modules to the same feed.
  An administrator imports a chosen version on the app's step library page; the
  app copies the step files into its step cache and records name, version, and
  hash in SQLite. No app redeployment is needed.
- **Feed registration:** the feed is registered on the PSU host with
  `Register-PSResourceRepository`. Repositories are per account: **Manage >
  Modules > Sources** lists those of the PSU service account (LocalSystem by
  default), so a feed for the admin console is registered as that account. A
  file share on the PSU host itself sees LocalSystem as `NT AUTHORITY\SYSTEM`,
  not as the computer account, and needs SYSTEM read access (checked on LAB
  2026-12-17). Any PSResourceGet repository type works:

  | Feed | Registration | Notes |
  | --- | --- | --- |
  | Azure Artifacts | NuGet v3 URL of the feed | PAT with Packaging read, write and manage as `-Credential`. PSResourceGet does not support the Azure Artifacts credential provider, yet 1.2.1 asks for it on a `pkgs.dev.azure.com` URL when only `-CredentialInfo` is set, so pass the credential explicitly (checked on LAB 2026-12-17) |
  | File share | UNC path, for example `\\psrepo\modules` | No server needed; share ACLs control publish and read |
  | Azure Container Registry | `https://<name>.azurecr.io` | Needs PSResourceGet 1.1.1 or later; `AcrPull` to read, `AcrPush` to publish. Signs in through the Azure CLI or Az PowerShell, or through `-CredentialInfo` with an Azure access token as secret and the tenant ID as secret name; ACR refuses a token of another tenant (checked on LAB 2026-12-17) |

  The app does not depend on the feed type: it only calls `Find-PSResource`
  and `Save-PSResource` against the registered repository name. It searches
  with the full module name or a wildcard pattern: on a file share,
  PSResourceGet 1.1.1 and 1.2.1 fail with "Could not parse version" when the
  name is a bare part of a dotted package name, such as `SQLDashboard` for
  `PowerShellUniversal.Apps.SQLDashboard`.
- **Git repository option:** the module can also live in a Git repository
  without any feed. A pipeline job running on the PSU host checks out a tagged
  version and copies the built module to
  `%ProgramData%\UniversalAutomation\Repository\Modules\<name>\<version>`,
  then restarts the PSU service: on LAB, a copied module appeared only after
  a restart. This is a plain file copy of one module folder, not
  PSU Git sync, so other content is untouched. Files in that folder are never
  edited in place on the PSU host.
- **Step modules from Git:** the step import page also accepts a folder
  source, such as a Git checkout on the PSU host, next to feed sources. The
  import still records name, version, and hash.

## Publishing to repositories

Phase 4 adds **Publish**. The app never pushes to the default branch; it
always opens a pull request so existing branch policies and reviewers apply.

```mermaid
sequenceDiagram
    actor Eng as Publisher
    participant UI as Wizard app
    participant Pub as Publisher adapter
    participant V as PSU secret vault
    participant R as Azure DevOps or GitHub

    Eng->>UI: Publish package to target
    UI->>Pub: Publish package and target
    Pub->>V: Get token by secret name
    Pub->>R: Create branch sql/definition-version
    Pub->>R: Commit package files
    Pub->>R: Open pull request with summary and diff
    R-->>Pub: Pull request URL
    Pub-->>UI: Store publication record
    UI-->>Eng: Link to pull request
    Note over R: Reviewers approve, merge triggers pipeline
```

| Platform | API | First authentication | Later authentication |
| --- | --- | --- | --- |
| Azure DevOps | Git Pushes and Pull Requests REST API | PAT in PSU vault | Entra ID service principal or managed identity |
| GitHub | Git Data and Pulls REST API | Fine-grained PAT in PSU vault | GitHub App |

## Pipeline deployment

Each install definition gets one pipeline. Standalone definitions with several
nodes install them in parallel; clustered definitions run one orchestrator job
that drives all nodes in the order shown in
[Multi-node install order](#multi-node-install-order).

```mermaid
flowchart LR
    pr["Pull request merged"] --> ci["Validate stage<br/>parse, lint, secret scan"]
    ci --> dev["Deploy Dev"]
    dev --> gate1{"Approval"}
    gate1 --> test["Deploy Test"]
    test --> gate2{"Approval"}
    gate2 --> prod["Deploy Prod"]

    subgraph run["Each deploy stage"]
        s1["Self-hosted agent<br/>with line of sight"]
        s2["Read secrets<br/>Key Vault or environment"]
        s0["Prerequisites job<br/>Test-Prerequisites.ps1, read-only"]
        s3["Run Install-SqlServer.ps1"]
        s4["Run Pester end-state tests"]
        s5["Publish logs and test results"]
        s1 --> s2 --> s0 --> s3 --> s4 --> s5
    end
```

- Deploy jobs run on self-hosted agents or runners inside the network that can
  reach the target nodes and the media share.
- Azure DevOps uses environments with approvals; GitHub uses environments with
  required reviewers.
- Every deploy stage starts with the read-only prerequisites job. When a
  handoff is still open, the stage fails before any change and lists the open
  requests; rerunning the stage later is safe.
- Installing from a network share on a remote node needs credential
  delegation. dbatools configures CredSSP when needed; the profile decides
  whether CredSSP is allowed or media is copied to the node first.

## Security

| Threat | Control |
| --- | --- |
| Secret leaks into package or repository | Secret reference names only; generator scans output for secret patterns and blocks |
| Malicious custom step | Step modules need a reviewed pull request and come only from the internal feed; packages pin step versions and hashes |
| Author bypasses Prod rules | Policies are evaluated server-side in the module, not only in the UI |
| Stolen publish token | Token lives in the PSU vault with least-privilege scope; later workload identity |
| Over-privileged pipeline account | Separate deploy identity per environment; cluster creation rights only where clusters are built |
| SQL team gains AD rights it should not have | Handoff mode: owner teams run requests with their own rights; optional delegation limited to one OU |
| Tampered handoff script | Requests carry the package hash; owner teams review the script before running it |
| Ticket connector used for server-side request forgery | Admin-only configuration; outbound URLs must match the allow-list |
| Forged status callback | HMAC signature required; a callback only triggers a read-only check and never sets `Verified` itself |
| Virtual accounts misused on clusters | Topology validator offers them for standalone only; LocalSystem and Network Service are never offered |
| Forged or replayed check result | HMAC per environment and channel, package hash, nonce, and 24-hour freshness checked by PSU (rules V1 to V5) |
| PSU pushes code into a customer network | Relay and pipeline run only checks from the hash-verified package; PSU sends request IDs, never scripts |
| Customer data crossing between MSP customers | Roles, requests, results, connectors, and keys are scoped to one customer environment |
| Signing key leaked during relay setup | One-time registration token, valid 24 hours and bound to one environment; the key itself is never sent by email or ticket |
| SQLite file theft on the PSU host | File ACL limited to the PSU service account and administrators; contains no secrets, only secret names |
| gMSA misuse | Only listed nodes may retrieve the password; checked before install |
| CredSSP credential exposure | Off by default; allowed per profile, or media copied to the node instead |
| Unauthorized wizard use | PSU authentication with Entra ID or Windows; role-based access per page |
| Script injection through wizard input | Inputs are validated by type and pattern and rendered as data in `.psd1`, never interpolated into code. Strings are written only in single quotes with every single-quote variant doubled, including `‘ ’ ‚ ‛`; the orchestrator reads data only with `Import-PowerShellDataFile` |
| Path traversal through definition or node names | Names match strict patterns (NetBIOS for computers); every package file path must resolve inside the package root |

## Non-functional requirements

| ID | Requirement | Measure |
| --- | --- | --- |
| N1 | Deterministic output | Same definition version and generator version give the same content hash over all package files; the zip container bytes may differ |
| N2 | Idempotent install | A second run on installed nodes changes nothing and exits 0 |
| N3 | Responsiveness | Each wizard step validates in under 2 seconds |
| N4 | Auditability | Every definition version, package, and publication records who and when |
| N5 | Offline media | Install works without internet; media and modules come from internal shares |
| N6 | Maintainability | Module test coverage of at least 80 % for merge, policy, topology, and generator |
| N7 | Upgradeability | dbatools version is pinned per package; upgrading is a profile change |
| N8 | Coexistence | Installing or removing the app changes no other resource in the PSU instance |
| N9 | Current platform | CI tests the app against the current PSU release |
| N10 | Status freshness | Direct: within 1 minute of a trigger. Relay: within one poll interval. Pipeline: within one check-only run. Every open request is asked for at least every 15 minutes |
| N11 | Lossless migration | Row counts and checksums match for every table after the SQLite to SQL Server migration |

## Delivery phases

```mermaid
flowchart LR
    p1["Phase 1: MVP<br/>standalone wizard incl. virtual accounts,<br/>SQLite, built-in steps, download zip"]
    p2["Phase 2: Extend<br/>step modules, policies, handoff mode,<br/>owner team page, direct and<br/>manual verification channels"]
    p3["Phase 3: High availability<br/>WSFC, AG, FCI on S2D, AG on FCI"]
    p4["Phase 4: Publish<br/>Azure DevOps and GitHub<br/>pull requests, pipelines,<br/>pipeline verification channel"]
    p5["Phase 5: Integrate<br/>ticket connectors, verification relay,<br/>SQL Server migration, FCI on iSCSI"]
    p1 --> p2 --> p3 --> p4 --> p5
```

Phases 3 and 4 are independent and may swap. The order above assumes
standalone installs reach pipelines through the downloaded package first.

## Acceptance criteria

1. An Author completes the wizard for a Dev standalone default instance with a
   gMSA and downloads a package that installs SQL Server on a clean test host
   without manual edits.
1. A standalone definition with virtual accounts installs without any AD
   object; the same choice is not offered for FCI or AG definitions.
1. Running the same package twice leaves the nodes unchanged on the second
   run.
1. A Prod definition that violates a policy cannot be generated, and the review
   step names the policy and layer.
1. Step 2 offers only SQL Server versions within Microsoft extended support.
1. An administrator imports a step module version from the feed, and it appears
   in wizard step 9 without an app redeployment.
1. Installing the app module into a PSU instance with existing content leaves
   all other resources unchanged.
1. No generated file contains a password, token, or key; the secret scan in the
   generator and in the pipeline validate stage both pass.
1. A Prod definition whose AD steps run in `Handoff` mode produces
   `prerequisites/requests.md` for the AD team. The pipeline's prerequisites
   job fails without changing anything while a request is open, and passes
   once the AD team has fulfilled it.
1. With the direct channel, a request becomes `Verified` within 15 minutes
   after the AD object exists, without anyone touching the app; a resolved
   ticket whose check fails shows `Check failed` and reopens the ticket.
1. The same package installs from an Azure Artifacts feed, a file share
   repository, and an ACR repository.
1. Phase 3: a three-node AG definition installs a WSFC with a cloud witness,
   three replicas, and a listener, and `Test-DbaAvailabilityGroup` reports
   healthy.
1. Phase 3: a two-node FCI definition on Storage Spaces Direct installs and
   fails over between both nodes.
1. Phase 4: Publish opens a pull request in a configured Azure DevOps and a
   configured GitHub repository, and merging it starts the definition's
   pipeline.
1. Phase 4: for a customer environment that PSU cannot reach, a check-only
   pipeline run turns a fulfilled request `Verified` without any inbound
   connection to PSU or into the customer network.
1. A manually uploaded result file with a wrong signature, unknown package
   hash, or reused nonce is rejected; a valid one sets `Verified`.
1. A member of one customer's roles sees no definitions, requests, results,
   or connectors of another customer.
1. A relay registered by the customer with a one-time token posts valid
   results; the same token cannot register a second relay.
1. Phase 5: a verification relay with only outbound HTTPS to PSU reports a
   fulfilled request within one poll interval, and runs no code it did not
   already have in the package.
1. Phase 5: a generic REST connector configured only with a URL, an
   authentication secret, and a payload template creates a ticket, and a
   signed callback triggers the check.
1. Phase 5: the migration script moves a populated SQLite database to SQL
   Server with matching row counts and checksums, and the app works against
   SQL Server afterwards.
1. Phase 1 addition: a definition that chooses SSMS installs SSMS 22 from
   the offline layout on nodes without internet, a second run changes
   nothing, and every run reports each node's SSMS version and whether it is
   older than the required version; a layout older than the required
   version stops the run before setup on a node that needs SSMS, and is
   only reported on a node that already has the required version.

## Open questions

No open questions remain as of Draft 0.15. All answers are recorded in
[Decisions taken](#decisions-taken). The detailed plan for phase 1, the
standalone MVP, is in the
[phase 1 plan](../plan/phase-1-standalone-mvp-plan.md); phase 2, extend, is
planned in the [phase 2 plan](../plan/phase-2-extend-plan.md).

## See also

- [dbatools `Install-DbaInstance`](https://dbatools.io/Install-DbaInstance/)
- [dbatools `New-DbaAvailabilityGroup`](https://dbatools.io/New-DbaAvailabilityGroup/)
- [PowerShell Universal modules](https://docs.devolutions.net/powershell-universal/platform/modules)
- [PowerShell Universal deployments](https://docs.devolutions.net/powershell-universal/config/deployments)
- [PSResourceGet with Azure Container Registry](https://learn.microsoft.com/powershell/gallery/powershellget/how-to/use-acr-repository)
- [Deploy a quorum witness](https://learn.microsoft.com/windows-server/failover-clustering/deploy-quorum-witness)
- [Configure Windows service accounts for SQL Server](https://learn.microsoft.com/sql/database-engine/configure-windows/configure-windows-service-accounts-and-permissions)
- [SQL Server lifecycle](https://learn.microsoft.com/lifecycle/products/?products=sql-server)
- [Azure DevOps Git REST API](https://learn.microsoft.com/rest/api/azure/devops/git)
- [GitHub REST API for pull requests](https://docs.github.com/rest/pulls)
