---
status: current
last-verified: 2026-12-10
owner: active-agent
source: docs/spec/sql-install-wizard-spec.md
---

# System patterns

## Architecture

Planned (spec Draft 0.6): thin PSU app UI over a testable PowerShell module
with a merge and policy engine, topology validator, template-based package
generator, validators, request tracker with ticket connectors, a publisher
with one adapter per platform, and a data access layer over SQLite.
Delivered as a Universal module. Full rationale lives in the spec.

## Decisions

1. Memory Bank: keep durable project context in `.memory-bank`.
1. Package, not script: generic orchestrator plus per-node `.psd1` data,
   pinned steps, Pester tests, pipeline YAML.
1. Layered configuration: baseline, environment, site, definition, node;
   lock, range, required, forbidden policies evaluated in the module.
1. Custom steps: manifest plus Test and Set script in versioned step modules;
   definitions pin step versions and hashes.
1. Publish only through pull requests, never to a default branch.
1. Universal module delivery (`.universal` folder) from a file share, Azure
   Artifacts, ACR, or a Git checkout copied to `Repository\Modules`. Never PSU
   Git sync or PSU Deployments: the instance holds other content.
1. SQLite on the PSU host behind a data access layer, daily `VACUUM INTO`
   backup; restartable, verified migration to a dedicated SQL Server
   database later (spec rules M1 to M8).
1. Data-driven SQL version list: hide versions past extended support, warn
   within 12 months.
1. HA topologies: standalone, FCI, AG, AG on FCI. Node-local phases run in
   parallel; `Cluster` and `HighAvailability` run once in fixed order.
1. Team silos: every step has an owner team and a mode, `Execute`, `Verify`,
   or `Handoff`, per environment. AD delegation on a SQL OU is preferred;
   handoff is the fallback.
1. Witness order: cloud, then disk only with shared disks, then file share.
   FCI storage: S2D first, iSCSI later. Single AD domain only.
1. Request status comes only from signed read-only check results; schedule,
   ticket callbacks, and Mark done just trigger them. Mark done without a
   result sets `Attested`; the pipeline prerequisites job is the final gate.
1. Verification channels per customer environment (MSP: PSU cannot reach the
   target): direct with the AD module, check-only pipeline run (MSP default),
   outbound relay pulling request IDs, manual signed upload. HMAC per
   environment, package hash, nonce; PSU never sends code.
1. Ticket connectors: ServiceNow, Jira, and generic REST (URL, secret
   reference, payload template, HMAC callback); mapped per customer
   environment and owner team.
1. Service accounts: gMSA default, domain user, and virtual accounts for
   standalone only. LocalSystem and Network Service are never offered.
1. Notification by email (Teams later); no automatic pipeline start in Prod.
1. MSP: pipeline channel is the default, relay where faster feedback is
   needed. Roles scoped per customer. Agents and relays operated by the MSP
   or the customer; keys handed over only through a one-time registration
   token.
1. Sampler only (`SimpleModule`) scaffolds and builds the module; the
   `.universal` folder and `dashboards/` pages are hand-written and copied
   into the built module with `CopyPaths`. CI: Azure Pipelines (plan P1, P7).
1. Run model: the package runs on one run host (PowerShell 7) that reaches
   nodes over WinRM, copies media with `Copy-Item -ToSession` (no CredSSP),
   and resumes from a per-node checkpoint after reboots (spec Q32).
1. Roles: the module ships base role `SqlWizard-User`; the app creates
   `<Customer>-<Role>` PSU roles with `New-PSURole`; the data access layer
   checks customer on every read and write (spec Q33).
1. Package identity is a content hash over sorted `path sha256` lines; the
   zip bytes may differ. `.psd1` data uses single-quoted strings only, with
   all curly single quotes doubled, read via `Import-PowerShellDataFile`
   (spec Q34).
1. Runtime: module and app need PowerShell 7.4+ (Core) and run in the
   module's own PSU environment `SqlInstallWizard` (type PowerShell7, from
   `.universal/environments.ps1`); no Windows PowerShell 5.1, no PSU
   integrated environment (plan P11, spec Q35 and A7).
1. PSU tests and spike S1 run on the LAB PSU host with the built module
   copied by `lab/Copy-SqlWizardModule.ps1`, never on a developer PSU (P12).
1. LAB scripts: pass values to `Invoke-LabCommand` with `-ArgumentList` and a
   `param ()` block, never `$using:` (AutomatedLab invokes from its own module
   scope). Post-deployment steps are idempotent, so a rerun completes an
   existing lab; MSI installs wait for the `Global\_MSIExecute` mutex (1618).
   Start PowerShell 7 inside `Invoke-LabCommand` with a script string or a
   temp `.ps1` and `-File`; `pwsh -Command { scriptblock }` without `-args`
   hung on SQLLabRUN1 (2026-12-17). From SQLLabRUN1 the second hop to the
   SQL nodes and the media share works in the AutomatedLab session.
1. PSU picks up a module copied into `Repository\Modules` only after a
   service restart (verified on LAB). Loaded DLLs lock the module folder, so
   stop PSU before replacing or removing it, then start it.
1. SQLite: bundle `Microsoft.Data.Sqlite` and SQLitePCLRaw in `lib/`, pinned
   to the versions the current PSU release ships; never load from the PSU
   install folder. `Import-SqliteLibrary` loads `e_sqlite3.dll` by path and
   refuses a different loaded version. Connections use `Pooling = false`.
1. PSU API security model `Strict` (default): Universal cmdlets in an app
   without connection parameters run as the signed-in user; `-Integrated` is
   refused (works only under Permissive/Integrated and bypasses authorization).
1. Customer roles: the admin page calls `New-PSURole` without connection
   parameters (signed-in admin's rights, Strict model); no app token, no
   secret variable in the `SqlInstallWizard` environment (S1 test 3).
1. Data access: every function takes a caller context from
   `New-SqlWizardDataContext` and opens one connection per call; access goes
   through `Get-SqlWizardCustomerAccess` and `Resolve-SqlWizardItemAccess`.
   Another customer's item looks missing (reads empty, writes not-found).
1. `SqliteConnectionStringBuilder` is a dictionary: in PowerShell, set only
   keys that are valid keywords (`DataSource`, `Pooling`) or use
   `$builder['Default Timeout']`; property names become dictionary keys.
1. Validation errors are objects {Step, Field, Message}; step 10 holds unknown
   answers. `Save-SqlWizardDefinitionVersion` checks access first, then
   validates, and throws ArgumentException with Data['ValidationErrors'].
1. Configuration merge: later layer replaces a setting as a whole; computed
   defaults (dbatools formulas) only fill unset maxMemoryMB, maxDop,
   tempDbFileCount; settings use an ordinal SortedDictionary for determinism.
1. Package generator (`New-SqlWizardPackage`): validates each node's
   effective settings, writes data files only through
   `ConvertTo-SqlWizardPsd1` and `Write-SqlWizardPackageFile`, keeps ids,
   times, and user names out of the package, then runs the parse check and
   secret scan before zipping; same hash for a version returns the existing
   package. `tests/Golden/Standalone` holds the expected files.
1. PSScriptAnalyzer `PSUseOutputTypeCorrectly` infers types only once their
   assembly is loaded, so findings depend on test order; return objects of
   bundled-assembly types with `Write-Output -InputObject`.
1. Package template (`source/PackageTemplate`, ASCII only): steps are
   `Steps/<Name>/step.psd1` plus `<Name>.ps1` with `Test-SqlStep<Name>`,
   `Set-SqlStep<Name>`, optional `Test-SqlStep<Name>Applicable`; the
   `SqlInstall` module dot-sources them and calls them by name, so Pester
   mocks with `InModuleScope SqlInstall` replace them. No
   `Export-ModuleMember` in `SqlInstall.psm1`: it makes PSScriptAnalyzer 1.25
   crash intermittently (thread race in `GetExportedFunction`); the manifest
   exports. `tests/QA/packageTemplate.tests.ps1` analyzes, parses, and
   secret-scans the template.
1. PSFramework (plan P13): app settings `SqlInstallWizard.*` are defined in
   `source/prefix.ps1` (ModuleBuilder `prefix`), orchestrator settings
   `SqlInstall.*` at the top of `SqlInstall.psm1`. Logging is asynchronous:
   call `Wait-PSFMessage` before reading a log, and after disabling a
   logfile instance wait until its file is unlocked (about 1 s). Logfile
   `IncludeModules` sees a script block run in a module's scope as
   `<Unknown>`; only module functions count. Never load two PSFramework
   versions in one process: AutomatedLab brings its own, so lab scripts
   generate packages in a child `pwsh`. A session that loaded and removed
   PSFramework (the build's tests do) cannot load it again (type data stays):
   run the build with `pwsh -NoProfile -File .\build.ps1` before lab scripts.
   The app manifest has no `RequiredModules`: `prefix.ps1` loads
   `System.Data.SqlClient` (bundled in `lib/` for PSU's PowerShell 7 host,
   which lacks it; PSFramework.dll signatures need it) and then imports
   PSFramework at the version in `Data/AppDependencies.psd1`. RequiredModules
   load before any module code, so they cannot do this.
1. Anything on a node that needs Active Directory (SQL setup validating gMSA
   and groups, Test-ADServiceAccount) runs as SYSTEM in a short-lived scheduled
   task: a WinRM session cannot pass credentials on (double hop, setup says
   "Access is denied"). No CredSSP. Setup's configuration file lives in an
   ACL'd folder (SYSTEM, Administrators) and is deleted after setup (user-confirmed 2026-12-13).
1. SQL-level dbatools calls in steps go through `Connect-SqlInstallInstance`:
   encrypted, trusting the self-signed certificate only when no tlsThumbprint
   is set; never change the process-wide dbatools trustcert default.
1. dbatools (latest) is in the build's `RequiredModules.psd1` only for the QA test
   that checks template dbatools calls (AST, separate pwsh); a new splat
   variable in the template must be added to that test's `splatKeys`.
1. Module versions (P13): package `RequiredModules.psd1` entries are
   `@{ MinimumVersion }` (dbatools, PSFramework: newest installed is used) or
   `@{ RequiredVersion }` (Pester only); manifests use `ModuleVersion`; the
   build fetches `latest`. `Select-SqlInstallModuleVersion` holds the rule.
1. App layer: pages call only exported `*-SqlWizardApp*` commands; they build
   the context with `Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState`,
   which reads `$User`/`$Roles` of the calling endpoint (module scope cannot
   see them). No user/role parameters. Tests set `$User`/`$Roles` in the It
   block and point `SqlInstallWizard.Database.Path` at the test database.
   An app command never calls another app command (the caller lookup would see
   module scope); shared logic goes into a private function taking `-Context`.
   Access errors: invisible item -> ItemNotFoundException; visible item without
   Author -> UnauthorizedAccessException.
1. UI: pages follow the spec mockups in `docs/spec/images` for the phase's scope
   (header `#1f3a5f`, content in `New-UDCard`, `New-UDTable -RemoveCard`,
   status as `New-UDChip`). Form `-OnValidate`: never return an invalid result
   without `-ValidationError` (PSU shows "Form is invalid"); treat an untouched
   form as valid and reject it in `-OnSubmit`.
1. Customers are never deleted (P15): `Customer.DeactivatedAt` set means no
   access for anyone in `Get-SqlWizardCustomerAccess`; only an Administrator
   with `-IncludeDeactivated` (admin page) sees them. Deactivate marks the DB
   first, then removes PSU roles; reactivate creates roles first, then clears
   the mark, and removes created roles on failure.
1. Wizard page: no `New-UDStepper`; own step bar and one `New-UDDynamic
   wizardBody`. Field IDs live only in `Get-SqlWizardAppStepInput`
   (`wizard-<field>`, `wizard-node-<i>-<field>`, `wizard-feature-<name>`);
   raw input goes through `Save-SqlWizardAppDraft` -> `ConvertTo-SqlWizardStepValue`.
   Draft document: `@{ topology; sqlVersion; nodes; answers }`.
1. Lists stored as JSON must stay arrays: wrap `if`/pipeline results in `@()`
   (`@(if (...) { ... })`); a one-element result otherwise unrolls to an object
   and reads back as a dictionary. Nested lists need `, @(...)`.
1. Wizard UI rules (user review): follow docs/spec/images per step; fields as
   label/control/note rows with fixed widths, never full-width inputs; checkboxes
   each on its own line; lists as tables; show only the fields the current choice
   needs (radio OnChange saves the draft and re-renders).

## PSU app pitfalls

- `New-UDTable` keys its columns by `-Property`. An action column (Edit,
  Clone) needs a property no other column uses, or its `-OnRender` never
  runs and the raw value shows (SQL Server versions page, 2026-12-16).
- With Windows authentication PSU 2027.1.1 puts the user's group SIDs into
  `$Roles` but does not add roles mapped to those SIDs by claim; the access
  check matches the group SID itself.
- `Write-PSFMessage` from a page scriptblock does not reach the app log: the
  logfile provider includes only messages from the module.
- A script from a module's `.universal/scripts.ps1` (`New-PSUScript -Module
  -Command`) is named `<Module>\<Command>`; `New-PSUSchedule -Script` takes
  that name.
- `Install-PSResource` cannot write into `Repository\Modules`; use
  `Save-PSResource -Path` there (or Manage > Modules) and restart PSU.
- Manage > Modules > Sources shows the PSResourceGet repositories of the PSU
  service account (LocalSystem): register a feed as SYSTEM (one-time
  scheduled task). A share on the PSU host itself sees LocalSystem as
  `NT AUTHORITY\SYSTEM`, not the computer account; grant SYSTEM read.
- PSResourceGet 1.1.1 and 1.2.1 on a file share: `Find-PSResource -Name
  SQLDashboard` (a bare part of a dotted name) throws "Could not parse
  version"; search the full name or `*SQLDashboard*`, with `-Prerelease` for
  a prerelease build. The step library must search the same way.
- PSResourceGet and ACR: a repository's `CredentialInfo` secret is read as an
  Azure AD token for `https://management.azure.com`, the secret name as the
  tenant ID. ACR refuses a token of another tenant ("unknown tenantId"); on
  the dev PC Az PowerShell and the Azure CLI are signed in to different
  tenants, so lab scripts take the token from `az account get-access-token
  --subscription <registry's>`.
- PSResourceGet 1.2.1 and Azure Artifacts: on a `pkgs.dev.azure.com` URL it
  asks for the (unsupported) Azure Artifacts Credential Provider even with
  `CredentialInfo`; it has no `-CredentialProvider` parameter. Pass
  `-Credential` (PAT as password) to Find/Save/Publish; Publish also needs
  any `-ApiKey`. The Azure CLI token is not accepted by the DevOps org
  `constantinhager`; use the PAT for the REST API too.
- Probing a PSU URL from PowerShell 7 over HTTP: `Invoke-WebRequest` refuses
  default credentials without `-AllowUnencryptedAuthentication` and throws on
  a redirect even with `-MaximumRedirection 0`; `HttpClient` with
  `AllowAutoRedirect = $false` returns the status code.
- Lab checkpoints and AD: restoring a SQL node to a Hyper-V checkpoint does
  not roll back AD. SPNs a former instance registered on the node's computer
  account stay (a virtual-account instance registers
  `MSSQLSvc/<node>.sqlwizard.lab[:port]` there), and a later gMSA install
  cannot add them (constraint violation). Check `setspn -Q
  MSSQLSvc/<node>*` on the DC after a restore and remove leftovers with
  `setspn -D`.
- Lab checkpoint `WP5-accepted` (and SQL2's `BeforeWP8`, taken from it)
  predates the node lookup grant: after restoring either, run
  `lab/Grant-SqlWizardNodeLookup.ps1` again, or the app's Look up buttons
  fail with Access is denied. Package runs from SQLLabRUN1 do not need it.
- AutomatedLab `Invoke-LabCommand` inside a `try` block (or with
  `$ErrorActionPreference = 'Stop'` in a script that wraps it in `try`)
  fails on a harmless inner `Get-LabMachineDefinition` "AddRange ... Value
  cannot be null" error; call it outside `try` with `Continue` and check
  the output.
- AutomatedLab on the Hyper-V host hangs now and then (seen 2026-12-17
  after 15:40): either while importing (no output after `Import-Lab`) or
  inside `Invoke-LabCommand` / `Copy-LabFileItem` before any session
  reaches the machine; `New-LabPSSession` + `Invoke-Command` and
  `Copy-Item -ToSession` never hung. Lab scripts that run long use one
  session per machine; drive them with a watchdog that restarts a run
  whose log stays empty for 90 s. A retry has always worked.
- The Sampler build's Clean task empties `output\`: never keep lab results
  there. Acceptance results go to `lab\results\` (git-ignored).
- SPN held by another account (for example the computer account after a
  virtual-account instance) breaks Windows logins to a gMSA instance with
  "Cannot generate SSPI context"; a merely missing SPN only loses Kerberos
  (NTLM still works). The Spn step fails on the first, warns on the second.
1. Step library (WP12): step code is never loaded by the app. Manifests via
   Import-PowerShellDataFile, scripts via the parser AST, PSScriptAnalyzer
   (imported lazily, minimum version from Data\AppDependencies.psd1), and
   Find-SqlWizardSecret. Step scripts may hold function definitions only.
   tests\QA\stepLibrary.tests.ps1 guards every source\Private file that names
   the step cache or step modules. The built-in source stores the location
   `Data\SampleSteps` and resolves Path from ModuleBase at run time.
