# Changelog for PowerShellUniversal.Apps.SQLDashboard

The format is based on and uses the types of changes according to [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The `Spn` step 2.0.0 belongs to the team `AD` and runs in PreInstall: it
  derives the SPNs from node, domain, instance, and port and reads and
  writes them over LDAP, without dbatools and without an installed
  instance. It still stops on an SPN that another account holds and never
  removes one.

### Added

- Customer software (phase 2 WP17 slice 2): **Administration > Customers**
  sets per customer **Software managed by** `MSP` (default) or `Customer`
  (only for a customer with an Admin role); switching keeps the values. A
  customer can require its own SSMS version instead of the global one and
  keep its own community tool archives, which replace the MSP's for its
  packages only. With `Customer`, its Admin role sets them on the new page
  **Customer > Software**. An Administrator sets them for every customer in
  the new table **Software per customer** on Administration > Software,
  which replaces the layout share table and shows each customer's inventory
  counts. Generate, step 8, the layout script, and the inventory flag use
  the customer's values. Migration `0019` adds the columns to `Customer`;
  own archives are stored in `customers\<customer id>` below the tool
  archive folder.
- Not refreshed inventories (plan P58): a node whose newest inventory was
  collected more than 30 days ago (setting
  `SqlInstallWizard.Inventory.StaleDays`) shows **Not refreshed for <n>
  days** and needs attention, also when its SSMS is current.
- Node inventory (phase 2 WP17 slice 1): every package run that is not a
  preview, `-CheckOnly` included, writes
  `results\inventory-<run id>.json` next to its logs, signed with the run
  host's key like a check result. Per node it lists the operating system,
  each SSMS version, and per SQL Server instance the build, edition,
  update level, and the versions of the community tools in `master`; a
  node the run cannot reach is listed with the error. Collecting changes
  nothing and never fails the run. The new page **Customer > Inventory**
  shows one row per node and instance with the SSMS flag against the
  version required today (`Current`, `Older than`, `Out of support`,
  `Not collected`), a **Needs attention** filter, and the history of a
  node. The start page warns about nodes that need attention, and the
  menu entry counts them. **Upload result** on Customer > Requests and
  **Upload inventory** on Customer > Inventory open one dialog that takes
  both files and reads their format; an inventory passes the same checks
  as a check result (spec V3, with the 24 hours), may be uploaded by the
  customer's Author too, and an older file than the one PSU holds keeps
  the newer inventory. Migration `0018` adds the tables `InventoryUpload`
  and `NodeInventory`.
- The direct verification channel (phase 2 WP16 slice 3): a profile can
  set the channel **Direct**. The PSU schedule
  `SQL Install Wizard direct verification` runs
  `Invoke-SqlWizardScheduledVerification` every 15 minutes and asks AD,
  read-only and as the PSU service account, whether each open or attested
  gMSA and SPN request is fulfilled: it sets `Verified`, `Checking` while
  the work is not done yet, or `CheckFailed` when a request marked done
  (`Attested`) fails the check (the latest check wins), adds the change to the request's timeline, and
  records each run. Requests of custom steps still need the run host's
  signed result, so a profile with Direct also owns signing keys. The card
  Verification of the profile has **Test AD query**; step 10 shows the
  channel, the last and the next check, and **Re-run verification**. The
  direct channel reads AD over LDAP (System.DirectoryServices) and needs no
  ActiveDirectory module, whose web service client the PSU host cannot load.
- Signed check results and **Upload result** (phase 2 WP16 slice 2):
  `Install-SqlServer.ps1 -CheckOnly` signs its result file with the key in
  the run host's secret `SqlWizardResultKey` (setting
  `SqlInstall.ResultKeySecret`); the key dialog now shows the key as
  `<key ID>:<key>`. The package carries `prerequisites/requests.json`, so the
  result names each request by its key. **Upload result** on Customer >
  Requests accepts the file only with a valid signature of a key of the
  profile that sets the manual channel, a key that is neither expired nor
  revoked, the content hash of a generated package whose requests the
  uploader sees, a new nonce, an age under 24 hours, and requests of that
  definition; otherwise it changes nothing and lists the checks. An
  accepted result sets Fulfilled requests `Verified` and open ones
  `CheckFailed`, also after `Attested` (the latest check wins; since slice 3
  an open request nobody reported done turns `Checking` instead), with the
  uploader in each timeline. Database migration 0016.
- Administration guide, section **Run host**: installing SecretManagement
  and SecretStore for the run account and storing the signing key with a
  masked prompt, which the key dialog and the package messages now show.
- Verification channel and signing keys (phase 2 WP16 slice 1): the profile
  editor gets the card **Verification**. A profile sets the channel
  Manual upload (later layers win; without one the channel is Manual), and
  the profile that sets it owns the signing keys of its run hosts. **+ Key**
  and **Rotate** create a key that is shown once and kept in PSU's secret
  vault (setting `SqlInstallWizard.SigningKey.Vault`, default `Database`); a rotated key stays
  accepted for 7 days, **Revoke** refuses a key at once and removes its
  secret. Each key shows when it was created and expires, with the days
  left; from 14 days before the expiry the card and the start page warn.
  Database migration 0015.
- Owner team roles (phase 2 WP15 slice 1): the card **Owner teams** on
  Customer > Profiles sets each team's identity group, which creates the
  PSU role `<Customer>-OwnerTeam-<Team>`; renaming the team moves the role,
  and removing it removes the role. The card shows each team's open
  requests, and a team with open requests is not removed. Migration `0014`
  adds the tables for prerequisite requests and their timeline.
- Prerequisite requests (phase 2 WP15 slice 2): generating a package stores
  its Handoff requests as `Sent`; a newer version carries a request it still
  has with its status and timeline and cancels the open ones it no longer
  has. The new page **Customer > Requests** lists them with filters, details,
  and the timeline, offers **Download Request-<Team>.ps1** with the team's
  open requests, and **Mark done**, which sets `Attested` with a note. An
  owner team member sees only the team's requests; the menu shows the
  number of open requests.
- Request status (phase 2 WP15 slice 3): step 10 shows for each request the
  status of the stored request and what the next package changes
  (unchanged, new, replaced, dropped). The start page gets the card
  **Requests for owner teams** with counts and one row per definition and
  team, with **Open step 10**. A member of only an owner team role sees
  **Start** instead of Install definitions, with the team's requests.
- Handoff to owner teams (phase 2 WP14 slice 2): the built-in step
  `GmsaAccount` (team `AD`, PreInstall, once) checks over LDAP that each
  gMSA exists and that every node may retrieve its password, directly or
  through a group, and in `Execute` creates it or adds the missing nodes
  with the Active Directory module of the run host, in the new setting
  **gMSA OU** of step 4. The package carries `prerequisites/requests.md`
  and `prerequisites/Request-<Team>.ps1` for every team in `Handoff`; the
  app writes the gMSA and SPN requests and fills a custom step's
  `RequestTemplate` and `Request.ps1` template. The orchestrator runs a
  prerequisites stage before any change, which tests the `Verify` and
  `Handoff` steps of PreInstall and Validate on every node;
  `Install-SqlServer.ps1` exits with code 2 while a request is open, and
  `-CheckOnly` runs only the stage and writes its result to `results/`.
  Step 4 shows what the AD team's mode means for the gMSA, also in
  `Execute`, where the SQL team's run creates it and needs no AD team;
  step 10 gains the section **Requests for owner teams** above the
  settings, with a rendered preview of requests.md; step 11 names the
  files to send. Step 6 shows per the AD team's mode who takes care of the
  SPNs, and its SPN table follows the port as typed. Step 9 shows one line
  per built-in step. Customer > Profiles lists only added owner teams; a
  team only a step names shows as a hint with Add. An *access denied* of another team's
  step in `Execute` names `Handoff` as the remedy.
- Owner teams and execution modes (phase 2 WP14 slice 1): the card **Owner
  teams** on Customer > Profiles lists `SQL`, the customer's teams, and the
  teams a step names that are not added yet, with their built-in steps,
  custom steps, and the profiles that set a mode; the customer's Admin adds,
  renames, and removes teams (migration `0013`, table `OwnerTeam`). A team a
  profile sets a mode for is not removed, and the message names the
  profiles. The profile editor gains the card **Execution modes per owner
  team** (Not set, `Execute`, `Verify`, `Handoff`; `SQL` fixed at
  `Execute`), stored in `Profile.ExecutionModes`; a later layer wins and a
  saved version keeps the modes. Step 9 shows a mode a profile sets
  read-only with its origin, a saved version pins that mode, and a step
  that does not offer it blocks saving with the profile's name.
- Wizard step 9, custom steps (phase 2 WP13 slice 1): every phase in run
  order, the built-in steps grey, and a tick box for each step the customer
  enabled. A ticked step opens its mode and its typed parameters in place; a
  step for another topology shows greyed with the reason. A newer enabled
  version is offered with **Use <version>**, keeping same-named parameter
  values. The checks refuse a retired or turned-off version, a missing
  required value, a wrong type, a missing dependency, a dependency that runs
  later, and a dependency cycle. Saving a version pins each step version with
  its hash, mode, and values (migration `0012`, rows immutable). Step 10
  shows them as a full-width card 9 after card 8, and a changed custom step
  as a row of the change table.
- The package carries the custom steps a definition version pins: each is
  copied from the step cache and checked against its pinned hash, with its
  mode and parameter values in `Definition.psd1`. The orchestrator gives a
  step its values in `$Context.Parameters`, runs `Verify` and `Handoff` as
  test only (`Handoff` names the owner team and the filled request), runs
  `FirstNode` and `Cluster` steps once on the first node, and refuses a
  missing or later `DependsOn`. A step retired or turned off since the
  version was saved stops the package with an error of step 9.
- Lab extension for phase 2 (LAB2): `lab/Initialize-SqlWizardLab2.ps1`
  builds an OU structure under `OU=SqlWizardLab` and moves the lab's
  servers, gMSAs, users, and groups there. It creates the AD team
  (`AD-SqlServiceAccounts`, delegated to create gMSAs and set their SPNs in
  `OU=SQL gMSAs`), the deploy identity `svc-sqldeploy` without AD rights,
  and the user `lab-outsider`, with random passwords kept in the local
  vault. It publishes the sample step module `lab/SqlInstallSteps.Lab`
  (step `AvExclusion`) to the lab feed and installs smtp4dev as a test
  mail server. It checks each part and can run again.
- Step library pages (phase 2 WP12 slice 2): **Administration > Step
  library** registers sources, finds versions in a dialog, and imports them
  with **Check and import**; a refused version shows every reason grouped by
  the module and by step, with **Copy as text**. The imported modules list
  their steps and the customers that use them, open a step's manifest,
  parameters, and README, and **Retire** or take back a module version.
  **Customer > Steps** shows a customer's steps as cards in run order, with
  each version's state and the definitions that use it, and enables,
  deprecates, retires, or turns off a version, or moves to a new version in
  one click. A customer gets an optional step maintainer group: its PSU role
  `<Customer>-StepMaintainer` (migration `0011`) changes the customer's steps
  and reads its definitions.
- Step library, engine (phase 2 WP12 slice 1, plan P18, P19, P35 to P37):
  migration `0010` stores step sources, imported step module versions,
  their steps with manifest and hash, and the state of each step per
  customer. An administrator registers a repository or folder, lists its
  `SqlInstallSteps.*` versions, and imports one: the app reads the
  manifests as data, parses the scripts without running them, runs
  PSScriptAnalyzer and the secret scan, and refuses a version with every
  reason. A version that passes is copied once into the step cache
  (`SqlInstallWizard.Step.CachePath`) and is enabled for no customer; a
  newer version deprecates the older ones. Retiring a step for a customer
  is refused while a definition's latest version uses it. The app imports
  its sample module `SqlInstallSteps.Sample` (step `MarkerFile`) on start.
  The PSU host needs PSScriptAnalyzer 1.24.0 or later to import step
  modules.
- Policies, engine (phase 2 WP11, plan P34): the baseline and every
  profile store rules next to their values (migration `0009`): Lock keeps
  the value the profile sets, Range limits a whole number or the memory
  left for Windows, Required needs a value, and Forbidden names choices,
  list items, or account types, each with an optional reason. The review
  lists every violation per node with the value's and the rule's layer,
  and saving a version and generating a package refuse a draft or version
  that breaks today's rules.
- Policies, pages (phase 2 WP11): the profile and baseline editors show a
  Locked switch next to each value, with the reason of the lock in the same row,
  and each other rule as a box with its reason and Remove, added with
  + Rule, plus the minimum memory left for Windows on card 8. Step 10
  lists every violation with the nodes, the value and its layer, and the
  rule with its layer and reason; Generate stays disabled while the
  latest version breaks a rule. The wizard shows a baseline lock as a
  read-only field, a locked field's tag as "Locked by" the layer with the
  reason of the lock, the other rules as hints next to the fields, and
  greys out forbidden choices.

- Phase 2 plan (`docs/plan/phase-2-extend-plan.md`, draft 0.6): work packages
  WP10 to WP20 for profiles, policies, step modules, handoff mode, requests,
  the direct and manual verification channels, node inventory, email, and
  role members, with the decisions P16 to P31 and the owner's answers to
  its open questions.
- Profiles, data layer (phase 2 WP10, slice 1): functions to read, add,
  rename, and change environment and site profiles and the global baseline;
  profile settings pass the same checks as the wizard answers of the same
  name. Migration `0005` records who changed a profile and when.
- Customer admin role (phase 2 plan P30): a customer role may hold the
  permission Admin, which includes every Author right and lets the role add,
  rename, and change its own customer's profiles. Migration `0006` allows
  the new permission.
- Customer > Profiles page (phase 2 WP10, plan P29, P33): the profile
  layers of one customer in merge order, such as Environment, Application,
  and Site, and the profiles of each layer, each with a line of what it
  sets. The customer's Admin role and PSU Administrators add, rename, move,
  and remove layers (only empty ones) and add, rename, and remove profiles
  (only unused ones; the message names the definitions that use one);
  Readers and Authors see them only. A user
  with roles in several customers chooses the customer; a user of one
  customer sees no selector.
- Profile editor (plan P32): one page per profile with a card per wizard
  step. Each row shows the input, the value the field inherits and from
  which layer, and a one-line explanation; one Save writes the whole
  profile. Every profile offers every setting, the setup media access
  included; the editor shows the baseline value under each field. Adding a
  profile asks only for its name.
- Profile layers (plan P33): a definition uses at most one profile per
  layer, and the merge runs baseline, definition, node, then the chosen
  profiles in layer order, so what a profile sets always wins; step 10
  names the origin as layer and profile, such as `Environment Prod`. The
  wizard shows a field that a chosen profile sets read-only with the
  profile's value, and step 1 lists the definition's own values a profile
  overrides, with **Use the profile values** to remove them. Migration
  `0007` turns environment profiles into the layer Environment and site
  profiles into the layer Site, keeps the
  definitions' choices, and moves the CredSSP media mode into the setting
  `mediaMode`. Step 1 chooses one profile per layer, and the definitions
  list shows the chosen profiles.
- A saved definition version keeps a copy of the baseline and of its
  profiles' settings (migration `0008`), so its package no longer changes
  when a profile changes later; step 10 lists profile changes since the
  latest version, and saving a new version picks them up.
- Easier to read profile values and changes (owner's choice from mockups):
  a wizard field that a chosen profile sets shows a lock tag with the
  profile's name instead of a list at the top of the step, and step 1 shows
  an overridden own value crossed out next to the profile value. Step 10
  shows the changes since the latest version as counts and a side by side
  table with readable labels and values and the source of each new value,
  instead of a list of text lines. Own values removed by **Use the profile
  values**, which do not change the server, follow in one grey note instead
  of red rows.
- Administration > Baseline profile page: the same editor with every
  setting, for PSU Administrators.
- The customers page takes an optional Admin group when a customer is added
  or its groups are edited; it creates the PSU role `<Customer>-Admin`.
- Menu group **Customer** for the pages of one customer, shown to every
  user with a customer role; **Administration** keeps what applies to every
  customer (plan P29).

### Fixed

- Changes since version N no longer lists a service account as changed when
  the draft stores its name and type in another order than the saved version.
- The sample step MarkerFile 1.0.1 writes its file with .NET: version 1.0.0
  failed on the node, where the script block runs in Windows PowerShell 5.1
  and `Set-Content` knows no `-Encoding utf8NoBOM`. The app imports 1.0.1 on
  start; it is off for every customer until enabled.
- A collation must be one of the collations SQL Server offers, in its exact
  spelling. The profile editor picks it from the same list as step 3 of the
  wizard; before, a profile accepted any name, for example `Test`.
- Step 1 no longer offers to remove an own value that only repeats the
  value a chosen profile sets: it changes nothing on the server.
- A setting value that came from a pipeline showed as JSON in readable
  texts, for example `"Mixed"` instead of the mixed authentication mode.

## [0.2.0] - 2026-12-18

### Added

- Release pipeline on GitHub Actions (`.github/workflows/ci.yml`): every
  pull request and push to `main` builds and tests the module on Windows; a
  push to `main` publishes a preview and a `v*` tag publishes the full
  release to the PowerShell Gallery and as a GitHub release
  (Sampler.GitHubTasks `Publish_Release_To_GitHub`), followed by a pull
  request for the CHANGELOG. Needs the repository secrets `GitHubToken` and
  `GalleryApiToken`. Build dependencies resolve through ModuleFast
  (`Resolve-Dependency.psd1`), locally and in CI; PSResourceGet got "Not
  Found" from the Gallery's v2 download URL on the GitHub runners.
- MIT license; the module manifest links the project and the license and
  carries the Gallery tags `app` and `PowerShellUniversal` that the official
  PSU apps use.
- Logo: the wizard's stepper leading to a database, with the wordmark
  "SQL Dashboard" (`assets/`). The README header shows the wordmark in a
  light and a dark variant instead of the text title, and the manifest's
  `IconUri` points at `assets/icon-256.png` for the PowerShell Gallery.
- Sampler module scaffold with build, test, GitVersion, and Azure Pipelines
  configuration.
- `New-UDSQLDashboardApp` returns the app with a start page.
- PowerShell Universal registration in `.universal/`: the app requires
  authentication and the `SqlWizard-User` or `Administrator` role, and the
  module ships the `SqlWizard-User` base role.
- QA tests that check the app files in the built module.
- AutomatedLab scripts in `lab/` that deploy and remove the test lab and copy
  the built module to its PowerShell Universal host. The copy script imports
  the copied module in a new PowerShell 7 process on that host and reports
  the full error, because PSU only logs that the module could not be loaded.
- The module requires PowerShell 7.4 or later on the Core edition, and the
  app runs in its own PSU environment `SqlInstallWizard` of type
  PowerShell 7, which the module ships in `.universal/environments.ps1`.
- Bundled `Microsoft.Data.Sqlite` 10.0.10 and SQLitePCLRaw 2.1.11 in `lib/`,
  the same managed assemblies PowerShell Universal 2027.1.1 ships, with a
  loader that refuses a different version already loaded in the process.
- `Update-SqlWizardDatabase` creates and migrates the SQLite database under
  `%ProgramData%\SqlInstallWizard` with versioned, hash-checked migrations
  and seed data for the supported SQL Server versions.
- Data access layer for customers, customer roles, install definitions,
  drafts, immutable definition versions, clones, and packages. Every read and
  write checks the caller's customer roles, and an item of another customer
  is reported like a missing one.
- Definition validation: name, path, port, account, and group patterns; the
  standalone topology rules, which refuse virtual accounts for FCI and
  availability groups; and the SQL Server version filter with a warning
  within 12 months of the end of extended support. Saving a definition
  version refuses an invalid definition. Editions offered: Express,
  Developer, Evaluation, Standard, and Enterprise; Express needs no agent
  account.
- Configuration merge of the baseline, environment, site, definition, and
  node layers, with the origin of every setting, the media mode from the
  environment profile, and computed defaults for max memory (dbatools
  formula, Express capped at 1410 MB), MAXDOP, and the TempDB file count.
- Package generator: a definition version becomes a zip with
  `Definition.psd1`, one data file per node with settings, origins, and
  facts, `RequiredModules.psd1` with the run-host modules, a
  README, the package template, and `manifest.json`. The content hash
  identifies the package and is the same on every machine and culture;
  generating the same content again returns the existing package. Data files
  are written by a deterministic serializer that keeps hostile strings as
  data. Every rendered file is parsed and scanned for secrets, and any finding
  stops the generation.
- Package orchestrator `Install-SqlServer.ps1` for the run host: checks the
  package against its manifest, imports the required modules, resolves secret
  references through SecretManagement in memory, and runs the built-in steps
  on every node over WinRM, one thread job per node. Each step tests first
  and changes the node only when the test fails, so a second run changes
  nothing. Supports `-WhatIf`, restarts nodes when a step needs it, resumes an
  interrupted run from a checkpoint, writes a transcript and a JSON log per
  node, runs Pester end-state tests, and fails when a log holds a secret.
  Its SQL connections stay encrypted; it trusts the instance's self-signed
  certificate only when the definition sets no TLS certificate. A QA test
  checks every dbatools call of the package template against the parameters
  of the newest dbatools.
- Built-in standalone steps: prerequisites, Active Directory module and gMSA
  check, media copy with hash check, power plan, instance install with SQL
  Server setup run as SYSTEM on the node (no CredSSP, no delegated
  credentials, offline without update media), TCP port and firewall, TLS
  certificate, SPNs (reported for the AD
  team when they cannot be registered), memory, MAXDOP and cost threshold
  recomputed from the real hardware, error logs, service restart, and the
  optional community tools.
- The generated README explains how to run the package.
- PSFramework for logging and configuration. The app reads its
  database, package, and log folders from PSFramework settings
  (`SqlInstallWizard.*`), which an administrator can override with
  `Set-PSFConfig` and `Register-PSFConfig`, and writes audit and access-denied
  messages as JSON lines to `%ProgramData%\SqlInstallWizard\logs`. The
  orchestrator logs through PSFramework, one JSON lines file per node and one
  per run, also from its parallel node jobs, and keeps run-host settings
  (`SqlInstall.RunRoot`, `ThrottleLimit`, `Restart.TimeoutSeconds`,
  `Node.MediaRoot`, `Setup.TimeoutMinutes`) as PSFramework settings.
- Module versions: packages and manifests require dbatools 2.9.3 and
  PSFramework 1.15.479 or later, and the run host uses its newest installed
  version; only Pester is pinned, to 6.3.0. The app module imports
  PSFramework itself, at the version in `Data/AppDependencies.psd1`.
- App commands `Get-SqlWizardAppCustomer`, `Get-SqlWizardAppDefinition`, and
  `New-SqlWizardAppCustomer` for the app's pages. They take the signed-in
  user from PowerShell Universal's `$User` and `$Roles`, never from a
  parameter, and keep every access check in the data layer.
- Customer admin page for administrators: adding a customer creates its PSU
  roles `<Customer>-Reader` and `<Customer>-Author` with the
  administrator's own rights, mapped to the group SIDs of the identity groups
  (claim type in the setting `SqlInstallWizard.Role.ClaimType`), and
  records the customer and its roles in one transaction; a failure removes
  the roles again.
- Administrators deactivate and reactivate customers on the customer admin
  page (`Disable-SqlWizardAppCustomer`, `Enable-SqlWizardAppCustomer`). A
  deactivated customer keeps its data, loses its PSU roles, and grants no
  access; reactivating creates the roles again for the recorded groups.
  Database migration `0002-customer-deactivation.sql` adds the status.
- Wizard, part 1: "+ New definition" on the start page creates a definition
  and opens the wizard page; definition names link to it. Steps 1 to 3
  (topology and nodes with memory and cores, optionally looked up over CIM; SQL Server version, edition, and media; features, instance, and
  collation) save the user's draft on Next, Back, and Save draft, and Next
  moves on only when the step is valid. Readers see the wizard read-only.
  New app commands `New-SqlWizardAppDefinition`, `Get-SqlWizardAppDraft`,
  `Save-SqlWizardAppDraft`, `Get-SqlWizardAppStepInput`,
  `Get-SqlWizardAppSqlVersion`, and `Get-SqlWizardAppNodeFact`.
- Wizard, part 2: step 4 (one account type for the Database Engine and SQL
  Server Agent: gMSA, domain user with a password secret, or virtual
  accounts; Windows or mixed authentication; sysadmin groups), step 5 (data,
  log, TempDB, and backup paths, and a volume check per node with one column
  per drive the paths use, optionally looked up over CIM), step 6 (port,
  firewall rule, SPN registration, TLS thumbprint), and step 8 (optional
  overrides, each showing its computed or SQL Server default, and optional
  tools). Node memory accepts a unit, so 4096 MB is read as 4 GB.
- Step 5 asks whether to check the 64 KB allocation unit (on by default). The
  new PreInstall step `AllocationUnit` then checks the data, log, and TempDB
  volumes with `Test-DbaDiskAllocation` and warns; it never formats a volume.
  The node lookup shows the allocation unit of each drive and explains when
  the PSU service account lacks read rights on the node.
- `lab/Grant-SqlWizardNodeLookup.ps1` grants the lab's PSU computer account
  read access on the SQL nodes for the lookup (Remote Management Users and
  WMI remote access on `root\cimv2`), and removes it with `-Revoke`.
- The wizard page follows the spec mockups: a step bar with numbered circles
  for all 11 steps (7 and 9 greyed out until their phase), the form with label,
  field, and note rows, check boxes and options in the same columns, tables
  for nodes, paths, service accounts, and SPNs, the profile layers next to
  step 1, and the volume check per node next to step 5. Step 4 shows only the fields of
  the chosen account type and the sa secret only for mixed mode; step 3 shows
  the instance name only for a named instance and offers every SQL Server
  collation in a searchable list (`Get-SqlWizardAppCollation`,
  `Data/Collations.txt`).
- Wizard, part 3: step 10 (Review and validate) checks the whole draft and
  the settings of every node after the baseline, environment, and site
  profiles are merged, lists the errors with a link to their step, shows
  warnings for memory left for Windows, MAXDOP above the cores, and volume
  sizes that differ between nodes, the effective settings grouped by wizard
  step in one card per step with a link back to the step, readable values
  instead of JSON (accounts, lists, Yes or No, MB), one column per node, and
  a tag naming the layer each value comes from, and the changes since the
  latest version.
  Step 11 (Generate) saves the draft as the next version, generates the
  package of the latest version, lists the packages with a zip download, and
  shows a summary of the newest package (start script, nodes, steps, tests,
  file count, and hash). Readers can review and download
  but not save or generate. New app commands `Get-SqlWizardAppReview`,
  `Save-SqlWizardAppVersion`, `New-SqlWizardAppPackage`, and
  `Get-SqlWizardAppPackage`.
- The start page shows one card per customer the user may see, with the
  number of install definitions, their status counts, and the user's
  permission; a click on a card opens the customer's definitions page
  (`/definitions/<customer>`) with the definition table, and Finish in the
  wizard returns there. The menu stays open on the left with icons
  (Install definitions, Customers).
  The app creates or migrates its database when it starts. The pages follow the
  spec mockups for the phase 1 scope: dark header, cards, a definition table
  with search, Topology and Environment filters, status chips (Draft, Saved,
  Generated), and the last package; creation times show as
  `yyyy-MM-dd HH:mm` UTC.
- `lab/Initialize-SqlWizardRunTest.ps1` prepares the lab for an orchestrator
  run: gMSA and sysadmin group, SQL Server 2022 Developer media on the media
  share, the required modules on the run host, and a generated package on
  SQLLabRUN1.
- Customer isolation tests through every exported app command: a member of
  another customer gets the same error as for an unknown ID, a Reader gets
  `UnauthorizedAccessException`, only an Administrator manages customers, and
  a refused call changes no table and writes no package file. A test fails
  when a new app command has no isolation case.
- Customers page: Edit groups maps a customer's Reader and Author roles to
  other identity groups (`Set-SqlWizardAppCustomer`). PSU has no command to
  change a role, so each changed role is created again under the same name
  with the new group's claim; on a failure the old roles and records come
  back. The table shows the Reader and Author group in their own columns.
- Start page: a user without a customer sees their named PSU roles in the
  note.
- Definitions page: Clone on a saved definition (`Copy-SqlWizardAppDefinition`,
  Author only) creates a new definition whose draft holds the answers of the
  latest version, with as many nodes but empty server names, memory, cores,
  and volumes, and opens the wizard on step 1. Version 1 of the clone is
  created on its first save, so no version names the source's servers. It
  replaces the disabled Clone selected button.
- SQL Server versions admin page (`/sql-versions`, Administrator only): the
  lifecycle table with each version's last day of extended support, days
  left, dbatools support, and whether step 2 offers it, warns, or hides it.
  Edit button at the end of each row (a column with a property of its own,
  since PSU keys table columns by property) and a form to add a version
  (`Set-SqlWizardAppSqlVersion`);
  versions are never deleted. The menu groups Customers and SQL Server
  versions under Administration. `Get-SqlWizardAppSqlVersion -IncludeUnavailable`
  also lists the hidden versions.
- Timing test `lab/Measure-SqlWizardStepValidation.ps1` for requirement N3: it
  times the validation of every wizard step 20 times on the lab's PSU host
  and fails when a 95th percentile reaches 2 seconds.
- `Backup-SqlWizardDatabase` writes a copy of the database with `VACUUM INTO`
  to `%ProgramData%\SqlInstallWizard\backups` and deletes backups older than
  14 days (settings `SqlInstallWizard.Backup.Path` and
  `SqlInstallWizard.Backup.RetentionDays`); a failed backup deletes none.
  `.universal/scripts.ps1` registers it as a PSU script in the app's
  environment.
- At app start, the data folders (database, packages, backups, logs) get an
  ACL without inherited entries: full control for the PSU service account,
  administrators, and SYSTEM only. When that fails, the app still starts and
  logs a warning.
- `.universal/schedules.ps1` runs the backup daily at 02:00.
- Lab check `lab/Test-SqlWizardFeedInstall.ps1` for requirement N8: it
  installs the packed module from the lab's file share feed, removes it, and
  installs it again, and compares the files of PSU's `Repository` folder.
- README sections on installing into PSU, backup and restore, and removal.
  The install section explains how a file share appears under Manage >
  Modules: register it as the PSU service account, give that account read
  access, and search with the full name or a wildcard.
- The lab deploy script grants `NT AUTHORITY\SYSTEM` read on the `PSRepo`
  share, because PSU on the same host reaches it as SYSTEM.
- QA test `tests/QA/package.tests.ps1`: the NuGet package holds the
  `.universal` files, `lib/e_sqlite3.dll`, and every file of the built
  module. It skips when no package of the built version exists, as after the
  build task alone.
- `lab/Test-SqlWizardFeedInstall.ps1 -Feed Acr|AzureArtifacts` publishes the
  package to Azure Container Registry or an Azure Artifacts feed and runs the
  install check from there; the PSU host holds the token or PAT only during
  the check. README sections on installing from ACR and from Azure
  Artifacts.
- Lab scripts for the phase 1 acceptance installs (WP8):
  `Initialize-SqlWizardAcceptance.ps1` prepares the gMSA, the run host, and
  checkpoints of the SQL nodes; `Invoke-SqlWizardAcceptanceRun.ps1` runs a
  package from the app twice on the run host and reports the checks. It
  removes the package's checkpoints from an earlier run first, so run 1
  tests every step, works through one remote session per machine instead of
  `Invoke-LabCommand` and `Copy-LabFileItem`, which hung now and then, and
  writes to `lab\results\wp8`, which git ignores and the build leaves alone.
  `Copy-SqlWizardModule.ps1` also works through one remote session.
- Wizard step 6: **Check in AD** looks up, as the PSU service account, which
  AD account holds each SPN the install will register
  (`Get-SqlWizardAppSpnCheck`). An SPN that another account holds shows as a
  conflict, with the `setspn -D` and `setspn -S` commands for the AD team;
  nothing is changed in AD.
- Package Prerequisite step: stops before the install when another
  program, for example another SQL Server instance, already listens on the
  definition's TCP port.
- Admin page **Tool archives**: keeps the archives of the three optional
  tools of step 8. An administrator downloads each from GitHub on the PSU
  host, or uploads the GitHub download when the PSU host has no internet;
  the page checks that dbatools accepts the archive and shows its date,
  size, and SHA-256 (`Get-SqlWizardAppToolArchive`,
  `Save-SqlWizardAppToolArchive`, setting `SqlInstallWizard.ToolArchive.Path`).
  Step 8 names a tool without an archive. The GitHub column tells whether
  GitHub has a newer version: it reads the commit id GitHub stores as the
  archive comment and compares it with the head of the tool's branch, asked
  from the PSU host at most once an hour, with a link to what changed.
- Wizard: saving a step drops an answer that no step offers any more, such
  as `toolsPath` from a draft saved before the Tool archives page, so
  Review does not report it.
- SSMS (WP9): step 8 offers **Install SQL Server Management Studio 22**
  (`installSsms`). The admin page **Tool archives** is now **Software**
  (`/software`) and also keeps the required SSMS version
  (`Get-SqlWizardAppSsmsVersion`, `Set-SqlWizardAppSsmsVersion`, migration
  `0003-software-requirement.sql`), compared with the current version of
  Microsoft's release channel, asked from the PSU host at most once an hour
  (setting `SqlInstallWizard.Ssms.ChannelUri`), and each customer's SSMS
  layout share (`Set-SqlWizardAppSsmsLayout`, migration
  `0004-customer-ssms-layout.sql`). The install files stay in the customer
  network: the page offers a script per customer
  (`Get-SqlWizardAppSsmsLayoutScript`) that downloads the SSMS bootstrapper,
  checks its Microsoft signature, and creates or refreshes the layout in the
  share. Generate records the required version in every node as
  `ssmsRequiredVersion` and the customer's share as `ssmsPath`, and stops
  when a definition installs SSMS and either is missing. A definition
  version that still holds the retired answer `ssmsPath` merges and
  validates without it.
- Package ManagementStudio step (PostInstall): installs SSMS 22 from the layout, or
  updates an older SSMS 22, as SYSTEM with `--noWeb --noUpdateInstaller`,
  after adding the intermediate certificate Microsoft Windows Code Signing
  PCA 2024 that the package carries in `Certificates/`; exit code 3010 asks
  for a restart (setting `SqlInstall.Ssms.TimeoutMinutes`). The Prerequisite
  step stops before setup when the package names no required version, and,
  on a node that still needs SSMS, when the layout is unreadable or older
  than the required version or the node does not trust the Microsoft roots.
  A node that already has the required SSMS is not blocked by a stale
  share; the report marks the share instead.
- Package runs report facts per step: a step may define
  `Get-SqlStep<Name>Report`, and each step result carries `Report` and
  `Attention` on every status without counting as a change. The
  ManagementStudio step
  reports each node's SSMS versions and marks an older SSMS 22, an SSMS
  out of support, or a layout share that is unreadable or older than the
  required version.

### Changed

- README rewritten for users: why to use the app, its features, the
  requirements, the install from the PowerShell Gallery, and the first steps
  in PowerShell Universal. The detailed reference that was in the README
  moved to `docs/administration-guide.md`, which also corrects the menu
  path to **Manage > Modules > Discover**.

### Removed

- The unused Azure Pipelines template `azure-pipelines.yml`.

### Fixed

- Package runs: after a step restarts a node, the orchestrator also waits
  until the instance's automatic SQL Server services run
  (`Wait-SqlInstallInstanceService`). A gMSA service starts only once the
  node reaches a domain controller, two minutes after the restart on LAB, so
  the next step and the end-state tests found SQL Server down. The service
  names reach the node one by one; wrapped once more, they arrived as one
  joined name that no service has, and the wait ended at once.
- Package OptionalTool step: dbatools downloads sp_WhoIsActive and the
  First Responder Kit from GitHub, so a run host without internet failed at
  the last step. A package now carries `Tools/<Tool>.zip` for every tool its
  definition chooses, from the Tool archives page, and Generate stops when
  an archive is missing; the step installs from it. A package without the
  archive leaves it to dbatools as before, and the Prerequisite step then
  stops the run before setup when the run host cannot reach github.com and
  has no cached copy.

- Package Spn step: when AD refuses an SPN, for example because another
  account already holds it, `Set-DbaSpn` returns `IsSet` false without an
  error, so the step reported only that its test still found a difference.
  It now reads the result. When another account holds the SPN, the step
  fails with that account and the `setspn -D` and `setspn -S` commands,
  because Kerberos would issue tickets for the holder and Windows logins to
  the instance would fail with "Cannot generate SSPI context". When only the
  rights are missing, it warns as before. It never removes an SPN from
  another account.
- Package checkpoint: a failed run left its checkpoint in progress, so the
  next run skipped every completed step without testing it, also after the
  node was fixed or restored. A failed run now ends its checkpoint and the
  next run tests every step; only a run that stopped without a result
  resumes. A pending SQL Server service restart carries over.
- Wizard: the list of fields to check no longer stays after a fix until the
  next Next or Save draft. While it shows, leaving a text field saves the
  step and checks it again; Look up on step 1 saves the facts it reads at
  once. A path on step 5 that moves to another drive updates its Volume and
  Check columns when the field is left.
- Customer access with Windows authentication: PSU passes a user's group
  SIDs to the app as roles but does not add the customer roles mapped to
  those SIDs by claim, so members of a customer's groups saw no customer.
  The access check now also grants a customer role when the caller holds the
  SID of the role's identity group, looked up once and kept for 15 minutes.
