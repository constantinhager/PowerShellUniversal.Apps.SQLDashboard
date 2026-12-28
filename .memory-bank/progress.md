---
status: current
last-verified: 2026-12-20
owner: active-agent
source: repository evidence
---

# Progress

## Current status

Implementation phase. WP0, LAB, S1, WP1 to WP6, and WP7 slice 1 on `main`;
WP7 slice 2 (Azure Artifacts, ACR) and WP8 open.

## Recent milestones

- 2026-12-10: Memory Bank initialized.
- 2026-12-10: Spec Draft 0.1 with diagrams and wizard wireframe.
- 2026-12-10: Spec Draft 0.2: decisions Q1 to Q9, HA topologies, Universal
  module delivery, SQLite, HA wireframe.
- 2026-12-10: Spec Draft 0.3: decisions Q10 to Q17, team-silo handoffs, S2D,
  13 wizard screens. Folder rename to `Apps` blocked by a file lock.
- 2026-12-10: Spec Draft 0.4: Q18 to Q22, built-in accounts, status flow,
  ticket connectors, migration specification, 3 new screens.
- 2026-12-10: Spec Draft 0.5: Q23 to Q27, MSP verification channels,
  virtual accounts only, verification channels screen.
- 2026-12-10: Spec Draft 0.6: Q28 to Q31, per-customer roles, channel
  operators and registration tokens; no open questions left.
- 2026-12-10: Folder renamed to `Apps`, git initialized, phase 1 plan
  Draft 0.1 with assumptions P1 to P7 for review.
- 2026-12-10: Plan Draft 0.2: P1 to P6 confirmed; PSU app template
  scaffold verified with a workaround; P7 Sampler wrapper and Azure
  Pipelines proposed.
- 2026-12-10: Plan Draft 0.3: PSU Plaster template dropped; Sampler only;
  P1 to P7 confirmed.
- 2026-12-10: Engineering review (20 findings) applied; plan Draft 0.4 and
  spec Draft 0.7 with Q32 to Q34 (run host over WinRM, roles created in
  PSU, content hash).
- 2026-12-10: Spec Draft 0.8 aligned with plan Draft 0.4: glossary, run host
  orchestrator behavior, rule A6, data model entities, injection and path
  traversal controls.
- 2026-12-12: WP0: Sampler scaffold, PSU app files, QA tests; build green
  (26 tests); `main` created, GitVersion versioning works.
- 2026-12-12: Plan Draft 0.5 and spec Draft 0.9: PowerShell 7 only (P11,
  Q35), S1 on LAB (P12); LAB scripts written, not run.
- 2026-12-12: Restored lost `plannedNames` lines in the LAB deploy script;
  both LAB scripts use `Set-StrictMode -Version 1.0`.
- 2026-12-12: LAB machines use the fixed prefix `SQLLab`; the deploy script
  no longer imports other labs for a collision check.
- 2026-12-12: First LAB run failed on `$using:` and MSI error 1618; deploy
  script now resumes an existing lab, waits for Windows Installer, retries.
- 2026-12-12: LAB network uses `-UseNat` for internet; lab PSU uses the
  Devolutions developer license.
- 2026-12-12: LAB redeployed with NAT; internet access verified.
- 2026-12-12: PowerShell 7 MSI with ENABLE_PSREMOTING restarted WinRM and
  aborted the session on SQLLabRUN1; option dropped, sessions reset after MSIs.
- 2026-12-12: App and base role load on LAB PSU after a service restart;
  copy script restarts PSU; spec Git option updated.
- 2026-12-12: `ai/wp0-scaffold` fast-forwarded into `main` and deleted;
  build on `main` green (0.2.0-preview0001, 26 tests).
- 2026-12-12: S1 test 1 prepared: SQLite libs pinned to PSU 2027.1.1 versions,
  loader, spike page; local run green (43 tests); pooling keeps file locked.
- 2026-12-12: S1 test 1 passed on LAB (PSU host process, PS 7.6.10, .NET 10,
  SQLite 3.49.1, no foreign SQLite assemblies); test 2 stepper page built.
- 2026-12-12: S1 test 2 on LAB: validation, skip, jump back, finish pass;
  -NonLinear label clicks skip validation; draft restore passed on rerun; test 3 roles page built.
- 2026-12-12: Copy script hung after Import-Lab; it now starts SQLLabPSU1,
  stops PSU with a time limit, and reports each step.
- 2026-12-12: S1 test 3: -Integrated refused under Strict, app token works;
  caller mode (signed-in user's rights) added per PSU docs.
- 2026-12-12: S1 done: caller mode creates roles without token; both
  packaging paths keep .universal and lib; plan P9, spec Q33 updated.
- 2026-12-12: Spike code removed; `ai/s1-spike` merged into `main`.
- 2026-12-13: WP1 data access layer: schema, migrations, seed, customer
  isolation; 220 tests green; mutation check proves isolation tests bite.
- 2026-12-13: `ai/wp1-data-access` fast-forwarded into `main` and deleted.
- 2026-12-13: WP2 validation and SQL lifecycle filter; save refuses invalid
  definitions; 334 tests green.
- 2026-12-13: Express edition added; Express needs no agent account.
- 2026-12-13: WP2 merged into `main`. WP3 configuration merge with origins and
  computed defaults; 387 tests green.
- 2026-12-13: WP3 merged into `main`. WP4 package generator: serializer,
  content hash, secret scan, parse check, golden package; 492 tests green.
- 2026-12-13: WP4 merged into `main`. WP5 orchestrator and 13 built-in steps in
  the package template; 577 tests green; LAB run prepared, not yet run.
- 2026-12-13: PSFramework for logging and configuration (P13): app settings and
  audit log, orchestrator per-node JSON logs and run-host settings; 587 tests.
- 2026-12-13: Lab SQL media now comes from the SQL 2022 ISO in LabSources; the
  retired SSEI web installer hung on a hidden dialog.
- 2026-12-13: First LAB run: restart, AD module, gMSA check, media copy pass;
  setup over WinRM failed (Access is denied, double hop). Setup now runs as
  SYSTEM via scheduled task (assumption A, user unavailable); 594 tests.
- 2026-12-13: Second LAB run: SQL 2022 installed as SYSTEM, Network and SPN
  changed; ResourceSetting failed on the self-signed certificate. Trust it per
  connection only without tlsThumbprint; 596 tests.
- 2026-12-13: Third LAB run: Connect-DbaInstance has no -EnableException. QA test
  now checks all template dbatools calls against dbatools 2.9.3; 597 tests.
- 2026-12-13: WP5 LAB accepted: SQLLabSQL1 installed (SQL 2022, gMSA), 7/7
  end-state tests; second run 0 changed; forced restart resumed at the next
  step (first LAB run).
- 2026-12-13: WP5 merged into `main` (1e54406). Lab kept: SQLLabSQL1 has SQL 2022
  installed (reference for rerun tests), SQLLabSQL2 is still clean.
- 2026-12-15: WP6 slice 1: app commands (identity from PSU caller scope),
  customer admin page creating PSU roles with group SID claims, start page;
  669 tests.
- 2026-12-15: LAB PSU: app fails to start, "module could not be loaded" (first
  PSU load since PSFramework was added). Copy script now runs an import check
  on SQLLabPSU1 and prints the full exception chain; cause still open.
- 2026-12-15: Cause found by instrumenting on LAB: PSFramework.dll needs
  System.Data.SqlClient, missing in PSU's PowerShell 7 host. App imports
  PSFramework itself after loading bundled SqlClient 4.9.1; app starts on LAB;
  670 tests.
- 2026-12-15: LAB check of WP6 slice 1 passed (customer Lab, roles with
  group SIDs, start page); page text, form hint, and date display polished.
- 2026-12-15: Pages restyled after the spec mockups; definition list gets
  Topology, Environment, Status, last package; 672 tests; deployed to LAB.
- 2026-12-15: Customer removal was not planned; plan decision P15 proposed
  (delete empty customers, deactivate customers with data).
- 2026-12-15: P15 confirmed as deactivate/reactivate only; migration 0002,
  access check excludes deactivated customers; 703 tests; migrated on LAB.
- 2026-12-15: LAB check of deactivate/reactivate passed (user).
- 2026-12-15: WP6 slice 2: wizard page with steps 1-3, new definition dialog,
  six app commands; 778 tests; deployed to LAB; checked by the user.
- 2026-12-15: WP6 slice 3: wizard steps 4, 5, 6, 8 with computed defaults per
  node; 783 tests; deployed to LAB.
- 2026-12-15: User review: volumes in step 1 and step 8 (4096 read as GB) not
  right. Volumes now on step 5 per spec, memory units, step 8 hints; 790 tests.
- 2026-12-15: Step 8 placeholders, 64 KB allocation check (new step), lookup
  Access is denied explained; grant script for LAB prepared; 796 tests.
- 2026-12-15: Wizard page rebuilt after the mockups (layout, dynamic account and
  instance fields, collation list, previews); 815 tests; deployed.
- 2026-12-15: Step bar as numbered circles, check boxes and radios aligned in
  columns, script preview removed (user review); 805 tests; deployed.
- 2026-12-15: WP6 slice 4: step 10 review (errors with links, checks, merged
  settings per node with origin, diff to latest version) and step 11 (save
  version, generate, download, package content); 4 app commands.
- 2026-12-15: LAB check of WP6 slice 3 (steps 4, 5, 6, 8) passed (user).
- 2026-12-16: Step 10 settings grouped by wizard step (one card per step,
  Edit link, a column per node, origin tags) with readable values instead of
  JSON (Format-SqlWizardSettingValue, Get-SqlWizardReviewSection); 897
  tests; deployed to LAB. Cards of one grid row have the same height, at
  most four per row. Step 11: package summary instead of the file list; broken
  Validation table (fixed text split into letters) removed. Start page: one
  card per customer (definition count, status counts, permission); a click
  opens the new page `/definitions/<customer>` (15-Definitions.ps1) with the
  table; Finish in the wizard returns there; permanent menu with icons; 899
  tests.
- 2026-12-16: Spec Draft 0.10: start page cards, permanent menu, step 10
  settings by wizard step, step 11 package summary, customer definitions
  page, no script preview in phase 1; text applies where it differs from a
  wireframe.
- 2026-12-16: First package downloaded from the app (SQL-LAB-01 v1,
  standalone, virtual accounts) installed on SQLLabSQL2 by the user from a
  Hyper-V checkpoint; second run of Install-SqlServer.ps1 also OK (user).
  Early evidence for acceptance criterion 2; WP8 repeats it with run logs.
- 2026-12-16: Contoso customer created by the user; card and page OK. Fixed
  stale wizard errors: leaving a text field rechecks while errors show, Look
  up saves the facts, a path on another drive updates Volume and Check; 899
  tests; deployed. Mixed mode needs SecretManagement and a vault on the run
  host, which the lab scripts do not set up yet (user: not now). Spec:
  wizard experience describes the own step bar instead of New-UDStepper.
- 2026-12-16: Slice 5 started on `ai/wp6-slice5`: AppIsolation.tests.ps1
  runs every exported app command as a foreign author, a Reader, and a
  non-administrator; refused calls change no table or package file; a new
  app command without a case fails the test. Mutation check: breaking the
  Author check fails 12 tests, breaking the membership check 7; 920 tests.
- 2026-12-16: Customers page: Edit groups (Set-SqlWizardAppCustomer,
  Set-SqlWizardCustomerRole). PSU has no Set-PSURole, so a changed role is
  removed and created again under its name with the new claim; rollback on
  failure. User asked for it: Contoso was mapped to SQLWIZARD\Domain Users.
  947 tests; deployed.
- 2026-12-16: LAB Reader check found: with Windows auth PSU puts the
  group SIDs into $Roles but does not add claim-mapped roles (cadmin saw no
  Contoso). Get-SqlWizardCustomerAccess also grants by the group SID (cached
  15 min). The page-level PSF log line never reached the log: the logfile
  provider includes only module messages. 950 tests; deployed.
- 2026-12-16: User check on LAB passed: cadmin (Author) and creader (Reader)
  see Contoso; the Reader cannot create or save. WP6 acceptance "a Reader
  cannot save, a member of one customer sees nothing of another" checked by
  tests and on LAB.
- 2026-12-16: Clone (Copy-SqlWizardAppDefinition, Clone button per saved
  definition row). Design: clone = new definition with a draft of the latest
  version's answers, same node count, empty names and facts; v1 on first
  save (the data-layer Copy-SqlWizardDefinition saves v1 at once and stays
  unused by the app). Spec W3 updated. 965 tests; deployed. User checked
  Clone on LAB: everything works.
- 2026-12-16: "Version admin page" of WP6 = admin page for the SQL Server
  lifecycle table (spec Supported versions), not a definition history (I
  had told the user the latter; corrected). Step 10 already shows changes
  since the last version. Added /sql-versions (Set-SqlWizardAppSqlVersion,
  Set-SqlWizardSqlVersion, Get-SqlWizardAppSqlVersion -IncludeUnavailable);
  no delete. 989 tests; deployed.
- 2026-12-16: Admin menu group "Administration". Spec Draft 0.11: wireframes
  redrawn (start page with customer cards and menu, new
  wizard-00-definitions.svg, step 10 settings-by-step cards, step 11 package
  summary), made with a generator script and checked as PNG via Edge headless.
- 2026-12-17: N3 timing test `lab/Measure-SqlWizardStepValidation.ps1` on
  SQLLabPSU1: 20 runs per step, medians 13-22 ms, highest p95 53 ms (step 2);
  WP6 done. The lab VMs were off after a host restart; Import-Lab hung until
  they ran again.
- 2026-12-17: User checked the Administration menu and the spec pictures;
  `ai/wp6-slice5` merged into `main` (fast-forward 54550dc). WP6 closed.
- 2026-12-17: WP7 slice 1 on `ai/wp7-delivery`. Backup-SqlWizardDatabase
  (VACUUM INTO, 14-day retention, failed backup deletes none), PSU script and
  daily 02:00 schedule (module script name `<Module>\<Command>` verified on
  LAB), data folder ACL at app start (LAB: SYSTEM + Administrators, PSU runs
  as LocalSystem), lab/Test-SqlWizardFeedInstall.ps1: 368 Repository files
  unchanged by install and removal, app 302 installed / 404 removed. Decisions:
  Azure Artifacts and ACR later (slice 2); customer roles and data folder stay
  on removal (README). 1015 tests.
- 2026-12-17: User checked WP7 slice 1 on LAB. Manage > Modules: feed
  registered as SYSTEM (scheduled task), SYSTEM read on the PSRepo share
  (deploy script), Discover search `SQLDashboard` fails in PSResourceGet
  1.1.1/1.2.1 ("Could not parse version"); full name or `*SQLDashboard*`
  works. README, spec, plan updated.
- 2026-12-17: Discover finds the module with `*SQLDashboard*` (user);
  `ai/wp7-delivery` merged into `main` (fast-forward 002ef9c). WP7 slice 1
  closed.
- 2026-12-17: Plan Draft 0.6 (acceptance rows 7 and 11). QA test
  `tests/QA/package.tests.ps1` on `ai/wp7-package-qa` closes the plan's
  promised `.nupkg` check: 7 tests pass after `pack,test` (1022 total), skip
  without a package. Merged into `main`.
- 2026-12-17: WP7 slice 2 on `ai/wp7-azure`. Decisions: create a Basic ACR
  and delete it after the test; admin install only (no Azure sign-in for the
  PSU service); PAT stored by the user in a local SecretStore vault
  `SqlWizardLocal`. ACR `sqlwizardlab41da` (rg-sqlwizard-lab, Germany West
  Central): feed check passed on LAB (368 files, 404/302/404/302, no secret
  left). Azure Artifacts waits for the user's organization name and PAT.
- 2026-12-17: Azure Artifacts feed `sqlwizard` created in
  `constantinhager/sqlwizard` (REST API with the PAT); feed check passed on
  LAB after passing `-Credential` to Save-PSResource (368 files,
  404/302/404/302, no secret left). ACR resource group `rg-sqlwizard-lab`
  deleted. WP7 done.
- 2026-12-17: `ai/wp7-azure` merged into `main` (78b161b). WP8 slice 1 on
  `ai/wp8-lab-install`: Initialize-SqlWizardAcceptance.ps1 (gMSA sqlsvc2 for
  SQL2, run host modules and access, checkpoints BeforeWP8) and
  Invoke-SqlWizardAcceptanceRun.ps1 (two runs, service accounts, logs to
  output\wp8). Decisions: gMSA default instance on SQL2, virtual-account
  named instance VA (port 14330) on SQL1, checkpoints, script runs the
  packages. SQL2 had a virtual-account default instance (checkpoint
  VirtualAccount, 2026-12-16); restored to WP5-accepted (user), BeforeWP8
  retaken. Lab checkpoints: Baseline, WP5-accepted, VirtualAccount (SQL2),
  BeforeWP8.
- 2026-12-17: WP8 slice 2. The user built WP8-Gmsa v1 and WP8-Virtual
  (v1 had port 1433 by mistake; v2 has 14330). WP8-Virtual-v2 passed first
  time (run 1 2.9 min, 4 changed; run 2 0 changed; 6/6 tests). WP8-Gmsa-v1:
  attempt 1 failed at Spn (stale MSSQLSvc SPNs on the SQLLABSQL2 computer
  account from the 2026-12-16 VA test; AD not rolled back with the VM;
  Set-DbaSpn returns IsSet False without throwing); SPNs removed with
  setspn -D (user OK), SQL2 restored to BeforeWP8; attempt 2 skipped all
  steps as "Resumed" (failed run left the checkpoint InProgress); the run
  script now removes the package's checkpoints before run 1; attempt 3
  passed (run 1 7.2 min, 6 changed; run 2 0 changed; 6/6 tests; services
  as sqlwizard\sqlsvc2$). Node lookup grant re-applied after the restore
  (user hint). Findings for slice 3: Spn duplicate handling, checkpoint
  after a failed run, port-in-use check.
- 2026-12-17: WP8 slice 3 on `ai/wp8-lab-install` (6745e27, 0d16178 and
  this commit): Spn step reads Set-DbaSpn's IsSet and fails when another
  account holds an SPN (SSPI breaks; seen on LAB), warns when rights are
  missing; failed run ends its checkpoint (Status Failed, restart flag kept);
  Prerequisite checks the TCP port; wizard step 6 Check in AD
  (Get-SqlWizardAppSpnCheck, user's idea) - user confirmed it shows the
  conflict. LAB: WP8-Gmsa-v1 (SPN on computer account) stopped at Spn;
  WP8-Virtual-v3 (port 1433) stopped at Prerequisite, nothing changed,
  checkpoint Failed; SPN moved back; WP8-Gmsa-v1 and WP8-Virtual-v2 reruns
  with the new template: 0 changed, 6/6 tests. Acceptance script uses
  New-LabPSSession + Invoke-Command (Invoke-LabCommand hung), results in
  lab\results\wp8 (output\ is emptied by the build; slice 2 run logs copied
  back from RUN1). Spec Draft 0.13, plan Draft 0.7. 1056 tests.

## Stable capabilities

- Module builds; built module carries `.universal/` and `dashboards/`.

## Open work

- WP7: Universal module packaging, install paths, data folder ACL, daily backup (N8).
- Create a remote.
- 2026-12-17: WP8 slice 4 on `ai/wp8-optional-tools` (user OK): optional
  tools never ran on LAB, and OptionalTool let dbatools download
  sp_WhoIsActive and the First Responder Kit from GitHub (N5). New answer
  `toolsPath` (step 8 "Tool archives", UNC, profile-settable) with
  `<Tool>.zip` = GitHub branch zips, passed as -LocalFile; Prerequisite
  stops on a missing archive, or on a download with no cache and no
  github.com (maintenance solution ships with dbatools). Lab:
  Publish-SqlWizardToolArchive.ps1 put the zips on
  \\SQLLabPSU1\Media\SqlTools; RUN1 has internet, so LAB proves the archive
  route only. Copy-SqlWizardModule.ps1 moved to one session (hung at the
  first Invoke-LabCommand; PSU was not stopped). 1064 tests. Next: user
  makes WP8-Virtual v4 (three tools, toolsPath), two runs on SQL1.
- 2026-12-17: WP8 slice 4 lab: WP8-Virtual-v5 (three tools, toolsPath on
  \\SQLLabPSU1\Media\SqlTools, port 14330; v4 still had 1433 and stopped at
  Prerequisite) passed: run 1 installed the three tools, run 2 no change,
  6/6. User then asked how an admin gets the archives -> toolsPath replaced
  (user OK): admin page "Tool archives" (13-ToolArchives.ps1; download from
  GitHub on the PSU host or upload; archive must hold one folder dbatools
  accepts), setting SqlInstallWizard.ToolArchive.Path, packages carry
  Tools/<Tool>.zip, Generate stops on a missing archive, step 8 names it.
  Publish-SqlWizardToolArchive.ps1 removed. 1116 tests; deployed to PSU1.
  Next: user fills the page and generates WP8-Virtual v6; two runs on SQL1.
- 2026-12-17: User checked the Tool archives page (GitHub download, upload,
  Generate refused without archive, v6 generated). Old zips removed from
  \\SQLLabPSU1\Media\SqlTools (folder deleted, user OK). New GitHub column:
  GitHub branch archives carry the commit id as zip comment
  (Get-SqlWizardZipComment); Get-SqlWizardToolLatestCommit asks
  api.github.com/repos/<repo>/commits/<branch> (10 s timeout, kept 1 h,
  failure 10 min; 60 unauthenticated requests/h); Get-SqlWizardAppToolArchive
  -CheckGitHub -> Current/Newer/Unknown/Missing/NotChecked + compare link.
  Stored archives on PSU1 = current heads. 1143 tests; deployed.
  Next: v6 two runs on SQL1.
- 2026-12-17: WP8-Virtual-v6-BA2FE55FEEF1 (carries Tools/*.zip) passed
  offline: RUN1 hosts blocked github.com/api/codeload/objects, RUN1 dbatools
  WhoIsActive cache deleted, sp_WhoIsActive dropped on SQLLabSQL1\VA; run 1
  "Installed WhoIsActive." from the package archive, run 2 NoChange, 6/6.
  Hosts block removed afterwards (github HTTP 200 from RUN1 in pwsh 7).
  Lesson: a reachability probe in a lab remote session runs in Windows
  PowerShell 5.1 (no HttpClient.Send); call pwsh inside the session.
- 2026-12-17: ai/wp8-optional-tools merged into main (ff, 8ac13fb). User
  asked for SSMS on the SQL servers with a current-version check and a
  report of older installed versions, minding MSP (no line of sight). Decided
  (spec Draft 0.14 Q36/Q37, Node inventory; plan WP9): SSMS 22 from an
  offline layout on the customer media share (vs_SSMS.exe --layout,
  --noWeb), required version on the Software admin page checked against
  https://aka.ms/ssms/22/release/channel (info.productDisplayVersion,
  22.13.2 on 2026-12-17), pinned in the package; Prerequisite checks the
  layout version; step Ssms installs/updates and always reports. Later:
  signed inventory upload (phase 2), per-customer required version
  (phase 2 policies), pipeline artifact (phase 4), runner/relay outbound
  HTTPS or broker (phase 5). WP9 slice 1 = LAB facts (layout size, VC++
  redist/certs, vswhere/state.json version, update from UNC).
- 2026-12-18: WP9 slice 1 (LAB facts) done. Layouts 22.13.2 and 22.12.1 on
  \\SQLLabPSU1\Media\SSMS\<version> (3.2 GB each, + PCA 2024 .crt in
  certificates\). SQL2 offline (default route removed; lab firewall is off):
  install from UNC as SYSTEM task exit 3010 (7.6 min), update exit 0
  (6.4 min), repeat update no-op (0.2 min). Offline needs intermediate
  "Microsoft Windows Code Signing PCA 2024" (thumbprint D30F05F6...2A94) in
  LocalMachine\CA, else exit 5003 InvalidCertificate
  (C:\Windows\SystemTemp\dd_bootstrapper_*.log). Version from uninstall key
  "SQL Server Management Studio 22" DisplayVersion. Decided: package carries
  the PCA cert from the template; roots must already be trusted. Checkpoint
  SQL2 "WP9-before-SSMS" exists; SQL2 now has SSMS 22.13.2. Next: slices 2-3.
- 2026-12-18: WP9 slices 2-3 built (branch ai/wp9-ssms). App: Software page
  (ex Tool archives) with SSMS required version vs release channel
  (1 h cache), step 8 SSMS fields + validation, generator records
  ssmsRequiredVersion (origin Administrator) and stops without it. Package:
  step ManagementStudio (install/update as SYSTEM via
  Invoke-SqlInstallSystemCommand, exit 3010 -> restart, 5003 -> installer
  log lines), Prerequisite SSMS problems, step report hook
  (Report/Attention on every status, not a change). Lessons: "Ssms" trips
  PSUseSingularNouns; template QA wants ASCII so the cert is PEM; Invoke-
  Command mocks need -RemoveParameterType Session. 1223 tests pass.
- 2026-12-18: WP9 redesign after user review: step 8 check box only;
  customer layout share + layout script on the Software page; install files
  stay at the customer. Restart fix: wait for automatic instance services
  after a node restart (gMSA services start late, NETLOGON 5719 at boot).
  1260 tests pass.
- 2026-12-18: second LAB run (WP8-Gmsa-v2-5AD0288C18D1) failed the same way:
  Invoke-Command -ArgumentList (, [string[]]$names), $timeout wrapped the
  list once more, so the node got one joined name, Get-Service found nothing
  and the wait ended at once. Lesson: the leading comma is only for a single
  array argument. Fixed; unit test now checks each name.
- 2026-12-18: user decision: SSMS layout/root checks only on a node that needs
  SSMS installed or updated; a current node with a stale share is not blocked,
  the ManagementStudio report marks the share (Attention). 1265 tests pass.
- 2026-12-18: WP9 slice 4 done on LAB: install, rerun, old-layout stop,
  older-SSMS update. Phase 1 acceptance table fully passed.
- 2026-12-18: repo pushed to GitHub (public); CI moved to GitHub Actions with
  Sampler.GitHubTasks (GitHub release) and Gallery publish; MIT license.
- 2026-12-18: logo (concept B, stepper leading to a database, wordmark "SQL
  Dashboard"); library set SD in C:\Users\const\Downloads\Logos\SQLDashboard
  (source\brand.psd1 + glyph SVGs); repo copies in assets/, README header,
  manifest IconUri (raw GitHub URL on main). Edge screenshot needs a wait
  loop after the launcher returns (skill renderer lacks it).
- 2026-12-18: README rewritten for users (why, features, requirements, Gallery install, getting started, roadmap); the old README moved to docs/administration-guide.md.
- 2026-12-18: release 0.2.0 published (Gallery and GitHub, tag v0.2.0;
  preview 0.2.0-preview0001 first). CI resolves dependencies with ModuleFast
  (PSResourceGet 1.3.1 got "Not Found" from the Gallery v2 download URL on
  GitHub runners; ModuleFast lags the newest release by one version, so the
  dbatools QA test may skip).
- 2026-12-18: phase 2 plan draft 0.1 (docs/plan/phase-2-extend-plan.md).
- 2026-12-18: phase 2 plan draft 0.2: user answered Q2-1 (shared step
  library), Q2-2 (yes, plus automatic rotation -> P24 now ECDSA key pair per
  run host, public key approved by fingerprint, in-band rotation every 90
  days; spec V2 change pending confirmation), Q2-3 (gMSA + SPN handoffs
  enough), Q2-4 (no mail server yet; LAB2 adds a test SMTP server), Q2-5
  (SSMS version per customer, P26 confirmed).
- 2026-12-18: user took back the key pair: P24 is again the shared HMAC key
  shown once (confirmed), plus the dashboard must show each key's creation
  and expiry date with a warning from 14 days before (spec V2, Draft 0.15;
  plan draft 0.3, table SigningKey).
- 2026-12-18: phase 2 plan draft 0.4: P16-P27 confirmed. P22 owner teams
  optional (no team = phase 1 behavior). New P28 (proposed): role members
  per app role as Windows group, OIDC group claim (Entra ID), or named user,
  for MSPs outside the customer's AD; WP20 Role members. P23: direct
  channel only with line of sight. Open Q2-6: Entra ID tenant for LAB.
- 2026-12-18: phase 2 plan draft 0.5: P28 confirmed; Q2-6 answered (user
  has an Entra ID tenant and sets up the app registration for LAB when
  WP20 needs it). User: no merge to main; keep committing to
  ai/phase-2-plan.
- 2026-12-18: plan draft 0.6: P29 (Administration = MSP-wide; new menu
  group Customer for one customer's pages; no selector for single-customer
  users), P30 (optional <Customer>-Admin role, permission Admin > Author,
  edits own profiles/policies/software), P31 (Customer.SoftwareManagedBy
  MSP|Customer; Customer > Software only when the customer manages it).
  Baseline stays in Administration. LAB2 approved by the user.
- 2026-12-18: WP10 slice 2 on ai/phase-2-plan (commits 9d3f6e3, 23ee4b8):
  Admin permission (migration 0006), Customer > Profiles, Administration >
  Baseline profile, optional Admin group on the customers page. 1487 tests
  green. Deployed 0.3.0 to SQLLabPSU1 with lab/Copy-SqlWizardModule.ps1:
  migrations 0005 and 0006 applied to the lab DB, app log clean; the
  owner's UI check is open. LAB2 approved by the owner; planned at the
  start of WP12, which brings the sample step module it needs.
- 2026-12-18: branch renamed to phase-2-WP10-slice2. Owner's LAB check of
  slice 2: customers, Admin group, and the reader view passed; the profile
  UI was rejected. Plan draft 0.7 adds P32 (editor page per profile with
  step cards; each layer offers only fitting settings), chosen from
  mockups. Profile editor built; the old settings table and dialog are
  removed.
- 2026-12-18/20: owner asked for more general profiles (environment-only
  customers need accounts; Prod+ERP and Dev+ERP). Mockups 6-8; owner chose
  "layers you combine" (plan P33, draft 0.8). Implemented on
  phase-2-WP10-slice2: migration 0007 (ProfileLayer, Profile,
  DefinitionProfile; old rows moved, IDs kept), every profile offers every
  setting incl. mediaMode, layer add/rename/move/remove, editor per profile,
  merge in layer order with origin "Layer Profile". Spec layering section,
  ER diagram, glossary, and CHANGELOG updated. 1585 tests; deployed to LAB
  and the lab DB migrated. Next: owner check, then slice 3 (step 1 picks a
  profile per layer).
- 2026-12-20: owner accepted the layers page and asked to remove profiles
  (e.g. an environment). Decision: removing a profile that definitions use
  is refused and the message names them (Remove-SqlWizardProfile,
  Remove-SqlWizardAppProfile, Remove button with confirmation). 1605
  tests; deployed to LAB.
- 2026-12-20: WP10 slice 3: step 1 chooses one profile per layer (draft),
  saved versions keep a copy of baseline and profile settings (migration
  0008, DefinitionVersion.Layers), packages use the copy, step 10 lists
  profile changes since the latest version. 1615 tests; LAB migrated.
- 2026-12-20: owner LAB check of slice 3: profile values did not apply
  because definition values won. Decision: profiles always win; wizard
  fields a profile sets are read-only; step 1 cleanup button removes the
  definition's overridden own values. 1635 tests; LAB deployed.
- 2026-12-20: WP10 look: owner picked mockups A (lock tag per field) and C
  (side by side changes in step 10); built with Compare -Detail records.
- 2026-12-20: step 10 changes: cleaned-up own values (no effect on the
  server) moved from red rows into one grey note (owner feedback).
- 2026-12-20: owner accepted WP10 on LAB ("Everything passes"); plan
  draft 0.9 records it.
- 2026-12-20: WP11 design from mockups of every rule: Lock as a switch on
  the profile's own value, inline rule box, Memory left for Windows as a
  minimum, greyed-out forbidden choices, optional reason (plan P34).
- 2026-12-20: WP11 slice 1: migration 0009 (Policies columns), catalog,
  rule check and normalizer, violation engine, review Violations and
  CanSave, version save and package refuse violations. 1740 tests.
- 2026-12-20: WP11 slice 2 (UI): editor Locked switch and rule box,
  memory left for Windows, step 10 violations table, Generate blocked,
  wizard hints and greyed-out forbidden choices, baseline locks applied
  like profile values. 1762 tests.
- 2026-12-20: owner feedback on the rule editor: rebuilt as one box per
  rule with Remove (mockup), lock reason beside the switch, wizard shows
  "Locked by <layer>" with the reason. 1773 tests.
- 2026-12-20: owner feedback: lock reason in the switch row; step 1 hides
  own values that only repeat the profile value (SameValue). 1786 tests.
- 2026-12-20: lock reason layout: grid max-content | 1fr (New-UDSwitch's
  label control takes all free width in a flex row). Step 1 box still shown
  on Contoso-01 was correct: Prod collation "Test" differs from the
  definition's Latin1_General_CI_AS; five equal copies were hidden.

- 2026-12-20: owner accepted WP11 on LAB.
- 2026-12-20: spec image wizard-10-review.svg redrawn with the failed
  policy check, the Policy violations table and Generate disabled.
- 2026-12-23: collations only from the SQL Server list, in profiles and the wizard. 1791 tests.
- 2026-12-23: LAB2 built and checked: OU structure, AD team delegation, deploy identity denied, step module from the feed, smtp4dev; second run changes nothing.
- 2026-12-23: WP12 slice 1 (step library engine): migration 0010, sources, find, validate, import into the cache, library, per-customer state, sample module imported on start; QA test that step library code never dot-sources, imports, or invokes step files. 1914 tests.
- 2026-12-23: WP12 slice 1 on LAB (dry run as SYSTEM): sample imported at app start, cache ACL SYSTEM + Administrators, SqlInstallSteps.Lab 1.0.0 from SqlWizardFeed valid with PSScriptAnalyzer 1.25.0; the real import is left for the owner on the slice 2 page. Fix: Copy-SqlWizardStepModuleSource creates the staging folder (Save-PSResource -Path needs it).
- 2026-12-23: WP12 slice 2 (step library pages, Customer > Steps, StepMaintainer role, migration 0011, Retire/Take back of module versions). 2045 tests.
- 2026-12-23: WP12 slice 2 fixes after the owner's LAB check: Customer > Steps buttons failed with an empty CustomerId because New-UDTableColumn -OnRender cannot see page variables (the row now carries CustomerId, CustomerName, StepName); step details redesigned (fact grid, chips, parameter cards, README as Markdown with HTML escaped outside code); every New-UDSelect gets inner padding via -Sx '& .MuiSelect-select'. LAB2 adds Contoso-StepMaintainer with user contoso-steps (vault SqlWizardLab-contoso-steps).
- 2026-12-23: WP12 accepted on LAB by the owner: SqlInstallSteps.Lab 1.0.0 imported from the Lab feed on the Step library page without a restart, steps enabled for Contoso on Customer > Steps; details dialog and dropdowns approved. Pitfall: New-UDChip -Variant accepts outlined and default only.
- 2026-12-23: WP13 slice 1 (wizard step 9 layout A, step 10 custom step table): migration 0012 adds Mode and Parameters to StepSelection and makes it immutable; the draft keeps customSteps (stepVersionId, mode, parameters) outside the answers so it never reaches node settings; Get-SqlWizardStepChoice, Test-SqlWizardStepSelection (incl. dependency cycle and run order), Compare-SqlWizardStepSelection; saving a version pins hash, mode, values. Pitfall: a loop variable $step inside a function with a $Step parameter takes the parameter's [int] type (PowerShell names are case-insensitive). 2085 tests.
- 2026-12-23: WP13 step 10 layout (owner chose mockup B): custom steps follow card 8 as a full-width card 9 with the table; a changed custom step is a row 'Custom step <name>' of the change table; the separate custom step table at the top is gone. 2085 tests.
- 2026-12-23: WP13 slice 1 accepted on LAB by the owner (step 9 tick, mode, parameters; step 10 card 9 and change table rows).
- 2026-12-23: WP13 slice 2 built: Copy-SqlWizardPackageStep (cache copy with hash check, kept out of New-SqlWizardPackage because the QA rule bans Add-Type in files that touch the step cache), CustomSteps in Definition.psd1, orchestrator modes/scope/DependsOn/Context.Parameters, first node runs alone first when once-steps exist. Turning off a step used by the latest version is refused by design; tests turn it off after a newer version drops it. Pester mocks keep mandatory parameter checks (Resolve-SqlInstallSecret -Settings). 2112 tests.
- 2026-12-23: WP13 LAB run 1 (WP8-Gmsa-v5-2AF2C20947CE on SQLLabSQL2): AvExclusion Changed then NoChange (C:\Temp from ExtraPaths applied); MarkerFile 1.0.0 failed: Invoke-Command script blocks run in Windows PowerShell 5.1 on the node (no -Encoding utf8NoBOM). Fixed as sample 1.0.1 (cache never changes); tests now pick sample 1.0.0 explicitly. Results in lab/results/wp13.
- 2026-12-23: WP13 accepted on LAB: WP8-Gmsa-v6-0C120F621CEE (AvExclusion 1.0.0, MarkerFile 1.0.1 via the Use 1.0.1 banner) generated twice with the same hash; run 1 changed MarkerFile only, run 2 changed nothing, end-state tests and secret scan passed. Results in lab/results/wp13 (git-ignored).
- 2026-12-25: WP14 slice 2 built (2273 tests): GmsaAccount and Spn 2.0.0 steps over LDAP, gMSA OU setting, requests.md and Request-<Team>.ps1 in the package, prerequisites stage with exit code 2 and -CheckOnly, access denied remedy, step 4/10/11 UI. Test lessons: a Pester mock body sees the calling step's variables (dynamic scope), so keep mock data in $script: of the module; @() around a mock that emits $null counts one item; a backtick or [ in a -like pattern is a wildcard escape or class.
- 2026-12-25: WP14 designed (P42 to P46, mockups mock6) and slice 1 built: migration 0013 (OwnerTeam, Profile.ExecutionModes JSON with json_valid check), Get/New/Rename/Remove-SqlWizardOwnerTeam (rename moves modes with json_set/json_remove; remove refused with profile names), Get-SqlWizardExecutionMode (later profile wins, SQL skipped), Set-SqlWizardProfile -ExecutionMode (team must exist, mode title-cased), modes in the layer and version copies, Get-SqlWizardStepChoice -ExecutionMode (ModeLocked/ModeOrigin, built-in steps carry OwnerTeam and Mode), locked-mode message in Test-SqlWizardStepSelection, Save-SqlWizardDefinitionVersion pins the effective mode. UI: Owner teams card on 30-Profiles, modes card in the profile editor (radio group per team, SQL fixed), step 9 badge or read-only radio. Test helper Initialize-SqlWizardTestTeamStep (module SqlInstallSteps.Team, steps of team AD). Boolean settings also use radio groups, so editor tests filter by profileMode- IDs. 2215 tests.
- 2026-12-25: WP14 accepted: spec criterion 9 passed on LAB with WP14-handoff-v1-82A2C4537EFD (gMSA sqlwp14$ and SPNs by Request-AD.ps1 as adteam1, instance WP14 on SQLLabSQL2, checkpoint BeforeWP14); owner UI review fixes (step 9 lines, owner teams hint, step 6 SPN mode and live port, rendered requests.md, key-order compare). 2289 tests. Results in lab/results/wp14 (git-ignored).
- 2026-12-25: WP15 designed (P47 to P50, mockups mock7) and slice 1 built: migration 0014, owner team roles (PSU role <Customer>-OwnerTeam-<Team> from the card Owner teams), access switch -OwnerTeam, rename/remove keep roles and requests in step, open requests block removal. 2315 tests. Lesson: Pester -ExpectedMessage is a -like pattern, so '(s)' is fine but '[' is not.
- 2026-12-25: WP15 slice 2 built: requests stored at Generate with carry-over and cancel, Customer > Requests with download and Mark done, menu entry for owner team members. Lessons: "$Var:" in a string is a scope reference, use ${Var}:; sed -i in Git Bash rewrites CRLF files as LF; Add-SqlWizardPackage wants a 64-hex content hash.
- 2026-12-25: WP15 slice 3 built: request status and draft changes in step 10, start page requests card, Start for owner team members. 2429 tests.
- 2026-12-25: WP15 accepted on LAB by the owner; PR 5 merged to main.
- 2026-12-25: WP16 slice 1 built: verification channel per profile, signing keys with PSU vault, expiry warnings. 2509 tests.
- 2026-12-27: WP16 slice 1 accepted on LAB (vault default Database, read-back diagnostics). 2510 tests.
- 2026-12-27: WP16 slice 2 built: signed -CheckOnly results, requests.json in the package, Upload result with the V3 checks and P54. 2553 tests.
- 2026-12-27: WP16 slice 2 accepted on LAB; run host SecretManagement set-up documented in the administration guide.
- 2026-12-27: WP16 slice 3 built: direct channel (migration 0017 CheckData + VerificationRun, PSU schedule every 15 minutes, Test AD query, Re-run verification in step 10). 2628 tests.
- 2026-12-27: WP16 slice 3 LAB review: direct checks over LDAP (AD module fails in PSU), keys folded for Direct, open outcome sets Checking until the work is reported done (CheckFailed only after Attested/Verified/CheckFailed). Option 1 (existing gMSA sqlsvc2$) verified on LAB.
- 2026-12-27: WP16 accepted on LAB by the owner (slice 3: direct channel; criteria 10 and 16).
- 2026-12-27: PR 6 merged to main; release v0.3.0-preview0004 on the Gallery and GitHub.
- 2026-12-28: WP17 designed from mockups mock9; owner chose the inventory table, the 24 h rule for inventory files, and the software pages (P55 to P57).
- 2026-12-28: WP17 slice 1 built: signed node inventory from every run (migration 0018), one upload dialog for both result files, Customer > Inventory with the SSMS flag, start page warning. 2716 tests; deployed to LAB.
- 2026-12-28: WP17 slice 1 accepted on LAB by the owner (inventory upload, SSMS flag Current, then Older after raising the required version).
- 2026-12-28: WP17 slice 2 built: customer software (managed by MSP or Customer, own SSMS version and tool archives, Customer > Software, Software per customer), stale inventory flag (P58). 2821 tests; deployed to LAB.
- 2026-12-28: WP17 slice 2 and WP17 accepted on LAB by the owner; Administrators edit every customer's software.
