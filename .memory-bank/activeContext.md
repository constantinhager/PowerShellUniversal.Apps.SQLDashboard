---
status: current
last-verified: 2026-12-28
owner: active-agent
source: repository evidence
---

# Active context

## Current focus

2026-12-28 (WP17 PR): PR 7 opened from phase-2-WP17 (slices 1, 2 and a test fix). CI failed once only on agents without PSU: Pester keeps the parameters of the first stand-in of a command for the whole run, so stubs of the same New-UD* command must share one parameter list; tests/Unit/SqlWizardTestHelper.ps1 Get-SqlWizardTestUdSignature holds it (commit 4a5cf4c). CI green. Next: owner decides the merge (publishes a Gallery prerelease); then WP18.

2026-12-28 (WP17 accepted): owner checked slice 2 on LAB (own SSMS version marks SQL2 older and back, own archive in a generated package, Use the MSP's, Customer > Software for Lab-Admin). Step 8 shows a changed archive once the step is drawn again (no live refresh, as on every step). Slice 2 committed on phase-2-WP17. Next: ask before pushing and the PR to main (merge publishes a Gallery prerelease); then WP18 (email incl. P58 nodes needing attention).

2026-12-28 (WP17 slice 2 LAB fixes): New-UDStack has no -Sx on the LAB PSU; a table column's OnRender sees none of the function's variables (rows carry CustomerId/CanEdit/Refresh), and a handler gets only variables it names itself (no shared $refresh block). Radio choice kept per drawing in $Session:SqlWizardSsmsMode. Administrators edit every customer's software (owner). Redeployed; owner rechecks the form.

2026-12-28 (WP17 slice 2 built): migration 0019 (Customer.SoftwareManagedBy MSP/Customer, SsmsVersion + ChangedAt/By). Private: ConvertTo-SqlWizardSsmsVersion (shared check, major 22), Get-SqlWizardCustomerToolArchivePath (customers\<guid> below ToolArchive.Path), Get-SqlWizardCustomerSoftware (ManagedBy, CanEdit = Administrator always, plus the customer Admin role for Customer (owner, LAB check), RequiredSsms own ?? global, SsmsSource, LayoutPath, Archives with Source Own/MSP; -SkipArchives), Assert-SqlWizardSoftwareEditor (ItemNotFound like unknown, Unauthorized naming who edits), Set-SqlWizardCustomerSsmsVersion, Set-SqlWizardCustomerSoftwareManagedBy (Admin only, Customer needs an Admin role), Add-SqlWizardToolGitHubStatus (shared). Public: Get-SqlWizardAppCustomerSoftware (-IncludeInventory, -CheckGitHub, -SkipArchives), Set-SqlWizardAppSoftwareManagedBy, Remove-SqlWizardAppToolArchive, Show-SqlWizardAppCustomerSoftware (form for both pages); -CustomerId on Save/Get-SqlWizardAppToolArchive and Set-SqlWizardAppSsmsVersion (-FollowGlobal); layout share and script use the editor rule. New-SqlWizardPackage, step 8, Inventory page use the customer's values (Origin 'Customer' for an own version). Inventory: RequiredSource, AgeDays, Stale (> setting Inventory.StaleDays, default 30), -Now. Pages: 34-CustomerSoftware (/customer-software, menu Customer > Software for editors of customer-managed customers), 13-Software table Software per customer with Edit modal, 10-Customers MSP/Customer toggle. 2821 tests, deployed to LAB. Next: owner LAB check (switch Lab to Customer needs its Admin group; own version 22.14.0 marks SQL2 older; own archive in a generated package), then PR phase-2-WP17 (ask first).
2026-12-28 (WP17 slice 1 accepted): owner confirmed the LAB check. Next: slice 2 (P57 customer software, P58 stale flag) as drawn in mock9 4 and 5.

2026-12-28 (WP17 decisions): slice 1 committed d2ae1eb on phase-2-WP17 (not pushed). Owner: inventory upload stays manual in phase 2; automatic routes stay as planned (phase 4 pipeline artifact, phase 5 relay incl. scheduled inventory between runs); PSU collecting itself at Direct sites also only in phase 5 with the outbound collection (P59). New P58: inventory older than 30 days flagged Not refreshed for <n> days, counts as Needs attention (WP17, slice 2); WP18 adds an email listing nodes needing attention per customer.

2026-12-28 (WP17 slice 1 built): package SqlInstall: ConvertTo-SqlInstallSignedFile (shared HMAC body signing), Get-SqlInstallToolVersion (Ola 'Version: yyyy-mm-dd', WhoIsActive 'v12.00', FRK @Version), Get-SqlInstallNodeInventory (one Invoke-Command: OS, SSMS uninstall keys, instances from 'Instance Names\SQL' with PatchLevel/Edition/IPAll port; then per instance Connect-DbaInstance "<node>,<port>" (throws by default, has -DisableException, no -EnableException) + SERVERPROPERTY and OBJECT_DEFINITION of the three tools in master; unreachable node = error 'Not collected: ...'), ConvertTo-SqlInstallInventory, Save-SqlInstallInventory (results\inventory-<run id>.json, never throws); Invoke-SqlInstall writes it in finally unless preview, result key read once. App: migration 0018 (InventoryUpload with Nonce UNIQUE, NodeInventory), Test-SqlWizardResultFile (shared V3 checks for both formats; nonce across CheckResult + InventoryUpload; inventory also for the customer's Author), Import-SqlWizardInventory (Nodes check against the package's Node rows, sanitizes, keeps newer stored inventory), Get-SqlWizardNodeInventory (flags NotCollected/None/OutOfSupport/NotSet/Older/Current against the global SSMS requirement), public Get-SqlWizardAppNodeInventory, Import-SqlWizardAppResultFile (dispatch on format), Show-SqlWizardAppResultImport, Show-SqlWizardAppResultUpload (one dialog for Requests and Inventory), page 33-Inventory, start page warning, menu 'Inventory (n)'. Pester runs the real command for a mocked command called inside its own mock, so nested New-UDElement calls are not recorded in UI tests. 2716 tests, deployed to LAB. Next: owner LAB check (generate a package, run it or -CheckOnly on the run host, upload results\inventory-*.json, SQL2 SSMS 22.13.2 Current; raise the required version, then Older), then slice 2.
2026-12-28 (WP17 design): PR 6 merged (v0.3.0-preview0004). Branch phase-2-WP17. Mockups mock9 (scratchpad): 1 signed inventory per run (format SqlWizardInventory/1, results\inventory-<time>.json), 2A table / 2B cards, 3 one upload dialog for both files, 4 Software managed by + Customer > Software, 5 Administration > Software per customer. Owner chose 2A, the same 24 h rule for inventory, and the rest as drawn (P55 to P57). Slices: 1 = package inventory + migration NodeInventory + upload + Customer > Inventory + start page; 2 = customer software (SoftwareManagedBy, per-customer SSMS version and tool archives, both software pages, Generate uses them).

2026-12-27 (WP16 accepted): owner accepted slice 3 and WP16 on LAB (criterion 10 and 16 OK; option 1 with the existing gMSA sqlsvc2$ verified both requests). Open-outcome rule: Checking until the work is reported done, CheckFailed only after Attested/Verified/CheckFailed. Next: ask before the PR phase-2-WP16 to main (merge publishes a Gallery prerelease); then WP17 (node inventory), WP18 (email), WP19 (phase 2 acceptance, then 0.3.0).

2026-12-27 (WP16 slice 3 LAB review): the ActiveDirectory module fails inside PSU (app and environment SqlInstallWizard): 'Could not load System.ServiceModel.NetTcp 4.9.0.0' (ADWS client not shipped with the PSU host). Direct checks now use Search-SqlWizardDirectory (System.DirectoryServices DirectorySearcher, -RootDse), like Find-SqlWizardSpnHolder; gMSA reads msDS-GroupMSAMembership as RawSecurityDescriptor + nested groups via LDAP_MATCHING_RULE_IN_CHAIN (same as the GmsaAccount step). RSAT not needed (installed on SQLLabPSU1 anyway, checkpoint BeforeWP16Rsat via Checkpoint-VM because Checkpoint-LabVM/Invoke-LabCommand fail in Get-LabMachineDefinition AddRange; New-LabPSSession + Invoke-Command works). PSU runs as LocalSystem on LAB. Owner chose: with Direct, keys fold under a details element 'Keys for custom step results (n)', open when keys exist. Test AD query returns Identity + Checks (Label, Passed true/false/null, Detail).

2026-12-27 (WP16 slice 3 built): Get-SqlWizardOwnerTeamRequest gives built-in requests a Check (Gmsa: domain, samAccountName, allowed; Spn: domain, account, spns), Sync stores it as PrerequisiteRequest.CheckData (migration 0017, also refreshed on an unchanged package). Test-SqlWizardDirectCheck (AD cmdlets with -LDAPFilter, escaped, -Server domain; Fulfilled/Open/Error), Invoke-SqlWizardDirectVerification (requests Created/Sent/Checking/CheckFailed/Attested with CheckData of versions whose channel is Direct; Error keeps status; event Source 'Direct check' only on change; VerificationRun row per run), Get-SqlWizardVerification (channel, last run, next quarter hour). Public: Invoke-SqlWizardScheduledVerification (in .universal scripts + schedule */15), Get-/Invoke-SqlWizardAppVerification, Test-SqlWizardAppDirectChannel (Admin; private Test-SqlWizardDirectChannel reads domain, one gMSA principals, one SPN). Keys and upload now also for a Direct profile (custom steps). Test helper Add-SqlWizardTestAdStub defines global AD stubs to mock. 2628 tests. Next: commit, deploy, checkpoint SQLLabPSU1 + RSAT-AD-PowerShell, owner LAB check (request Verified within 15 min after the AD object exists).

2026-12-27 (WP16 slice 2 accepted): owner confirmed the LAB check (signed -CheckOnly, upload accepted, nonce and signature refusals). Owner asked for run host docs: docs/administration-guide.md section Run host (SecretManagement + SecretStore per run account, offline Save-PSResource, password timeout, Authentication None only for a dedicated unattended account, Set-Secret -SecureStringSecret (Read-Host -AsSecureString) to keep the key out of history, rotate/revoke, SqlInstall.ResultKeySecret). Key dialog and package messages show the masked form. Next: slice 3 (direct channel, PSU schedule, Test AD query, Re-run verification, RSAT on SQLLabPSU1 with checkpoint first).

2026-12-27 (WP16 slice 2): package SqlInstall: Get-SqlInstallResultKey (Get-Secret of setting SqlInstall.ResultKeySecret, default SqlWizardResultKey; value 'k-XXXXXX:<base64>' or key alone), ConvertTo-SqlInstallCheckResult (file {format SqlWizardCheckResult/1, signature 'HMACSHA256:<hex>', body}; signature over the exact body text as written, indented by 2 spaces, so PSU checks JsonElement.GetRawText(); requests[] per requests.json entry with outcome Fulfilled/Open/Error/NotChecked and observed per node). Get-SqlWizardRequestFile adds prerequisites/requests.json (requestKey, team, step, title of Handoff requests). App: migration 0016 CheckResult (Nonce UNIQUE), Get-SqlWizardVerificationProfile (later layer wins, current Profile rows of the version's Layers JSON), Import-SqlWizardPrerequisiteResult (checks File, Package (P53 via Get-SqlWizardPrerequisiteRequest -DefinitionId), Signature (tries keyId or all keys of the profile, FixedTimeEquals), Key, Nonce, Fresh 24h/+10min, Requests; applies P54, events per request), public Import-SqlWizardAppPrerequisiteResult, Upload result dialog on 32-Requests. Key dialog shows/copies 'k-XXXXXX:<key>'. Next: build, deploy, LAB check with a real -CheckOnly on the run host.

2026-12-27 (WP16 slice 1 accepted): LAB had no vault BuiltInLocalVault; default SigningKey.Vault is now Database (works on LAB, the app reads the key back). Read-back tries $Secret: then Get-PSUVariable -ValueOnly then Get-Secret; on a failed read-back Set-SqlWizardSigningSecret probes every vault and names the readers that work. Owner confirmed + Key, Rotate, Revoke (secret gone from Platform > Variables), disabled buttons without Manual, delete refused with unrevoked keys. 2510 tests. Next: slice 2 (signed -CheckOnly, Upload result).

2026-12-25 (WP16 slice 1): owner chose P51-P54 (channel per profile, upload by anyone seeing a request, latest check wins, RSAT on SQLLabPSU1 OK). Built: migration 0015 (Profile.VerificationChannel, SigningKey table: KeyId PK k-XXXXXX, SecretName SqlWizardSigningKey_XXXXXX, ExpiresAt +90d, AcceptedUntil, Revoked*), Get/New/Revoke-SqlWizardSigningKey (New takes -StoreSecret scriptblock inside the transaction), vault wrappers Set/Get/Remove-SqlWizardSigningSecret (New-PSUVariable -Vault from setting SigningKey.Vault default BuiltInLocalVault, read back via Get-PSUVariable -ValueOnly; unverified on LAB), public Get/New/Revoke-SqlWizardAppSigningKey, profile editor card Verification (radio profileChannel Not set/Manual, keys table in New-UDDynamic signingKeys-<id>, modal shows key once), start page warning. Channel is operational (not snapshotted in versions). 2509 tests. Next: LAB check of the vault round trip, then slice 2 (signed -CheckOnly + Upload result).

2026-12-25 (WP16 start): owner decided no 0.3.0 release now; 0.3.0 follows the phase 2 acceptance (WP19). Branch phase-2-WP16. Mockups mock8 (scratchpad): 1 channel per profile + signing keys (create shown once, rotate, revoke, days left, warning), 2 run host -CheckOnly signs with SqlWizardResultKey from the vault (result names the request key, not the ID, since the package is hashed before requests are stored), 3 Upload result on Customer > Requests (accepted table / refused checklist, timeline), 4 Direct channel with Re-run verification in step 10 and the start page key warning. Waiting for the owner's choice on the open WP16 questions.

2026-12-25 (WP15 accepted): owner confirmed all LAB checks (Start for adteam1, step 10 status and replaced SPN, start page card with Open step 10, cancel + recreate after a port change). PR 5 phase-2-WP15 to main merged on the owner's go-ahead (publishes a prerelease). Next: WP16 (verification channels, Upload result) per the phase 2 plan.

2026-12-25 (WP15 slice 3): Get-SqlWizardRequestKey (shared key of Sync and Compare), Compare-SqlWizardPrerequisiteRequest (draft vs stored: Unchanged / New / Replaced by team+step / Dropped / Verify; done ones not listed when gone), review RequestStatus, step 10 card columns Team (mode), Request, Status, This draft, From. Start page: card Requests for owner teams (tiles open/attested/check failed, rows per definition+team at the current version, Open step 10 via $Session:SqlWizardOpenStep[defId] = 10 read once by the wizard). Owner-team-only users: menu Start instead of Install definitions, start page shows only the team card. Get-SqlWizardPrerequisiteRequest -DefinitionId. 2429 tests. Next: deploy, owner check, WP15 LAB acceptance, PR to main (ask first).

2026-12-25 (WP15 slice 2): Sync-SqlWizardPrerequisiteRequest runs at the end of New-SqlWizardPackage (new and unchanged package): RequestKey = SHA256 of TEAM|step|canonical {title, details}; carry = same row moves to the new version/package with an event, new = Sent with events Created + Sent, open ones the version drops = Cancelled; done ones and newer-version ones untouched; only Handoff stored. Get-SqlWizardRequestScope (AllTeams / TeamIds / Admin per customer), Get-SqlWizardPrerequisiteRequest (Events, LastChange, CanMarkDone), Complete-SqlWizardPrerequisiteRequest (Attested + note), Get-SqlWizardPrerequisiteRequestScript (Request-<Team>.ps1 from the team's open requests of the version via Get-SqlWizardRequestFile, download event), Get-SqlWizardRequestCustomer (menu + page). Public: Get-SqlWizardAppRequestCustomer, Get-SqlWizardAppPrerequisiteRequest, Complete-SqlWizardAppPrerequisiteRequest, Get-SqlWizardAppRequestScript. Page 32-Requests (/requests): filter buttons, rows expand via onClick on tr, detail rows split 'Label: value', timeline. Menu: Customer group also for owner-team-only users. Test fixture Initialize-SqlWizardTestRequestData. 2413 tests. Next: deploy, owner check on LAB (generate WP14-handoff with Lab AD team + group), then slice 3 (step 10 + start page).

2026-12-25 (WP15 slice 1): migration 0014 (CustomerRole rebuilt with Permission OwnerTeam + OwnerTeamId, CHECK both or neither, unique partial index; PrerequisiteRequest with OwnerTeamId ON DELETE SET NULL and TeamName kept; RequestEvent). Get-SqlWizardCustomerAccess -OwnerTeam returns CustomerId -> team IDs (an OwnerTeam row grants nothing otherwise; Administrator gets none). Set-SqlWizardOwnerTeamGroup (private, DB) + Set-SqlWizardAppOwnerTeamGroup (resolve claim first, refuse an existing PSU role name, replace the PSU role, put the record back on failure). Rename moves RoleName + request TeamName, public rename creates the new PSU role first and removes the old last; remove refuses open requests (Created/Sent/Checking/CheckFailed) and drops the role. Card: Group (role) + Open requests columns, Edit modal (name + group), optional group in + Team, Remove disabled with open requests. Test helper New-SqlWizardTestRequest inserts a request directly. 2315 tests. Next: deploy, map AD-SqlServiceAccounts to SqlWizard-User on LAB (owner OK), owner check, then slice 2.

2026-12-25 (WP15 design): PR 4 merged (v0.3.0-preview0002), branch phase-2-WP15 off main. Mockups scratchpad mock7 (owner team role on the card, Customer > Requests as adteam1 with detail/timeline/Download/Mark done, step 10 status + start page card, lifecycle). Owner chose: requests created when a package is generated (P47, Created+Sent together), carry over the same request by team/step/objects (P48), team group on the Owner teams card (P49, CustomerRole Permission OwnerTeam + OwnerTeamId, PSU role <Customer>-OwnerTeam-<Team>), Mark done by team, customer Admin, Administrator -> Attested (P50). Slices: 1 = migration 0014 + team group/role + access; 2 = requests at generate + Customer > Requests page; 3 = step 10 status + start page.

2026-12-25 (review 2): Compare-SqlWizardDefinition now uses ConvertTo-SqlWizardCanonicalJson (draft stored engineAccount as name/type, version as type/name, so Changes since version listed them). Step 9 chip after the step name in a 460px name column. Commit 2a10820, 2289 tests. WP14 accepted by the owner; PR phase-2-WP14 to main opened and merged on the owners go-ahead (publishes a prerelease). Next: WP15.

2026-12-25 (later): Criterion 9 passed on LAB (lab/results/wp14/WP14-handoff-v1-82A2C4537EFD/result.md, ignored by git); checkpoint BeforeWP14 on SQLLabSQL2 taken first; AD now holds sqlwp14$ with its two SPNs, SQLLabSQL2 runs MSSQL$WP14 on 14334. Owner feedback fixed: step 9 one line per built-in step (name, description, team/mode chip; "Execute · SQL team" without the team), Profiles lists only added teams with a hint + Add for step-only teams, step 6 SPN table in New-UDDynamic 'wizard-spn-section' follows the typed port ($Session:SqlWizardSpnPort), Mode column and notice by AD mode, preview requests.md only rendered. Draft state has OwnerTeams (names of added teams); step 4/6 ignore modes of a team not added.

2026-12-25: Owner feedback on slice 2: the requests card moved above Settings by wizard step; Preview requests.md is Show-SqlWizardAppRequestPreview (tabs Preview via New-UDMarkdown after ConvertTo-SqlWizardSafeMarkdown, Markdown via read-only New-UDCodeEditor); step 4 gained the Execute notice (the SQL team alone can do gMSA and SPNs: no AD team, no mode, Execute). New lab script lab/Invoke-SqlWizardHandoffRun.ps1 for criterion 9: CheckOnly 2, run 2 with no node, Request-AD.ps1 on SQLLabDC1 as adteam1 via $PSDefaultParameterValues, CheckOnly 0, install, rerun 0 changes. Owner allowed own gMSA/SPN names in the lab: sqlwp14$ in OU=SQL gMSAs, named instance WP14 on SQLLabSQL2, port 14334. 2288 tests.

2026-12-25: PR #3 merged WP10 to WP13 into main (merge commit 271197c; main published 0.3.0-preview0001 to the Gallery and GitHub). WP14 continues on branch phase-2-WP14. Slice 2 built (2273 tests): GmsaAccount step (LDAP state via msDS-GroupMSAMembership + LDAP_MATCHING_RULE_IN_CHAIN, create with the run host's AD module), Spn 2.0.0 (PreInstall, AD, LDAP, no dbatools), setting gmsaOu (Kind DistinguishedName), Get-SqlWizardOwnerTeamRequest + Get-SqlWizardRequestFile (requests.md and Request-<Team>.ps1, CRLF, no hash/time/user), Definition.psd1 ExecutionModes only when set (golden package unchanged otherwise), orchestrator: Get-SqlInstallStep -ExecutionMode (team mode wins, SQL ignored), Invoke-SqlInstallPrerequisite, -CheckOnly with results/prerequisites-<run id>.json, status Waiting and exit code 2, access denied remedy naming Handoff; wizard step 4 notice, step 10 requests card with requests.md preview, step 11 notice. Next: deploy to LAB, owner check, then the criterion 9 LAB run (Prod AD = Handoff, new gMSA, exit 2, AD team runs Request-AD.ps1, run passes); lab AD changes need the owner's OK. Then PR phase-2-WP14 to main (publishes a prerelease; ask first).

2026-12-25: WP14 slice 1 built and committed (owner teams card, profile modes card, modes in the version copy, step 9 read-only mode; 2215 tests). Next: deploy to LAB, owner checks slice 1, then slice 2 (GmsaAccount, Spn 2.0.0, requests and scripts, prerequisites stage, -CheckOnly, LAB run for criterion 9).

2026-12-25: WP14 designed with mockups (scratchpad mock6: owner teams card, profile modes card, steps 4/9 read-only mode, step 10 requests card, requests.md + Request-AD.ps1 + run console). Owner took all recommendations: owner team names now on Customer > Profiles, roles in WP15 (P42); any profile of any layer sets modes, later layer wins, baseline Execute (P43); profile mode wins over step 9, read-only with origin (P44); prerequisites stage covers Verify/Handoff steps of Validate and PreInstall, later ones wait in place (P45). P46 (mine, owner informed): GmsaAccount built-in (LDAP test, AD module on run host for Execute, setting gMSA OU), Spn 2.0.0 moves to PreInstall with LDAP test, requests.md + Request-<Team>.ps1 plain commands (custom steps: RequestTemplate + optional Request.ps1 template, text substitution only), access denied names Handoff. Slice 1 = app side (migration 0013 OwnerTeam + Profile.ExecutionModes, cards, version copy, step 9 lock); slice 2 = built-in steps, package requests, prerequisites stage, -CheckOnly, LAB.

2026-12-23: WP13 slice 1 built (step 9 layout A with tick, mode, typed parameters, Use <version> banner; checks P39/P40 with cycle; version pins StepSelection rows; step 10 custom step table). Accepted on LAB 2026-12-23 (step 10 layout: option B, full-width card 9). Slice 2 built and WP13 accepted on LAB 2026-12-23 (WP8-Gmsa-v6). Next: WP14 (execution modes per owner team and environment, requests.md and scripts per owner team, prerequisites stage, -CheckOnly) (generator copies pinned steps from the cache with hash check, orchestrator passes Parameters, Verify/Handoff, FirstNode/Cluster, DependsOn, RequiresReboot; LAB run twice).

2026-12-23: WP12 accepted on LAB (import of SqlInstallSteps.Lab without restart, Customer > Steps works). Next: WP13 (wizard step 9 picks enabled steps, generator copies pinned step versions, orchestrator runs them). Earlier: WP12 slice 2 (pages and role) built, 2045 tests. Mockups chosen
1 (Step library as one page: Sources, Find versions dialog, Imported step
modules), 3 (import result modal), 5 (Customer > Steps cards with upgrade
banner), 6 (optional Step maintainer group on the customers page). Migration
0011 allows CustomerRole.Permission StepMaintainer; Get-SqlWizardCustomerAccess
-StepMaintained (StepMaintainer counts as Read otherwise); Get-SqlWizardCustomer
CanMaintainSteps; Set-SqlWizardStepModuleStatus (Retire refused while a latest
definition version uses a step, Take back = Deprecated); Get-SqlWizardStepReadme;
library UsedBy (per customer) and EnabledFor (admin). Public wrappers
*-SqlWizardAppStep*, Set-SqlWizardAppCustomerStep, Show-SqlWizardAppStepImportResult,
Show-SqlWizardAppStepDetail (README as text in a pre). Pages 14-StepLibrary
(/step-library, Administrator) and 31-Steps (/steps, shown when a customer
CanMaintainSteps). Pitfall: an apostrophe in a single-quoted page string
breaks the whole page parse. Next: commit, deploy, owner imports
SqlInstallSteps.Lab 1.0.0 on the page (criterion 6) and tries Customer > Steps.
2026-12-23: WP12 slice 1 (engine) built, 1914 tests. Owner's answers:
StepMaintainer is a separate role that also reads (P35); a new version is
off until a maintainer enables it (P36); the sample ships enabled-able as
SqlInstallSteps.Sample / MarkerFile (P37). Migration 0010 replaced the
unused Step/StepVersion/StepSelection tables with StepSource,
StepModuleVersion, StepVersion (manifest json, hash), CustomerStep (no row
= Off), StepSelection. Functions: Test-SqlWizardStepModule (never runs step
code), Add/Get/Remove-SqlWizardStepSource, Find-SqlWizardStepModule,
Copy-SqlWizardStepModuleSource, Import-SqlWizardStepModule (returns Refused
with reasons; cache written once via a .partial folder then Move-Item),
Get-SqlWizardStepLibrary, Set-SqlWizardCustomerStep (Administrator for now),
Initialize-SqlWizardStepLibrary (app start, after Update-SqlWizardDatabase,
in try/catch). Next: deploy, import SqlInstallSteps.Lab 1.0.0 from source
SqlWizardFeed on LAB (PSScriptAnalyzer must be in PSU Repository\Modules),
then slice 2 mockups (Administration > Step library, Customer > Steps,
<Customer>-StepMaintainer role).

2026-12-23: LAB2 built and checked (lab/Initialize-SqlWizardLab2.ps1, idempotent,
checkpoint BeforeLAB2 on DC1/PSU1/RUN1). OU=SqlWizardLab: Servers\{SQL,Management},
Service Accounts\{SQL gMSAs (delegated to AD-SqlServiceAccounts), Deploy},
Users\{Contoso,Teams,Staff}, Groups\{Contoso,Roles,Delegation}. Accounts adteam1,
svc-sqldeploy (SQL-Deploy: local admin on SQL1/SQL2/RUN1), lab-outsider; passwords
in vault SqlWizardLocal as SqlWizardLab-<name>. Feed \\SQLLabPSU1\PSRepo has
SqlInstallSteps.Lab 1.0.0 (RUN1 repo name SqlWizardLab). smtp4dev service on PSU1:
SMTP 25, web http://SQLLabPSU1:5100. Lab script pitfalls: AutomatedLab copies the
caller's ErrorActionPreference (use Continue around AL calls; never wrap AL in try);
@( @(..) newline @(..) ) flattens, use , @(..). Next: WP12 step library.

2026-12-23: collations only from Data\Collations.txt (Test-SqlWizardValue
Collation: exact spelling, hint for a case mismatch); profile editor draws
collation as New-UDAutocomplete with Get-SqlWizardAppCollation. Lab Prod
still stores `Test` from the lock test: saving Prod and step 3 of its
definitions now show the error until it is changed. 1791 tests. Next:
LAB2, then WP12.

2026-12-20: owner accepted WP11 on LAB ("Everything is good now"). Open
offer: collations in profiles and the wizard only from the collation list
(Prod accepted "Test"). Next per plan: LAB2 (approved), then WP12 step
library; WP20 role members is independent.

2026-12-20 (owner feedback): lock reason now in the switch row (nowrap,
reason box flex 1 1 auto, textbox FullWidth). Step 1's "own values have
no effect" box lists only values that differ from the profile value:
Join-SqlWizardProfileAnswer -Detail adds SameValue, compared with the new
shared ConvertTo-SqlWizardCanonicalJson (sorted keys; the policy check
uses it too). Use the profile values still removes equal copies as well.
1786 tests.

2026-12-20 (WP11 owner feedback): the rule box with a check box per type
and a "Reason for the lock" row confused the owner (two reasons, no way to
delete, lock reason never visible). Rebuilt to the approved mockup:
Show-SqlWizardAppPolicyRule draws one box per rule (hidden marker textbox
profileSetting-<name>-rule-<Type> = on, inputs, reason, Remove which
empties profileSetting-<name>-rule-<Type>-row); Show-SqlWizardAppPolicyRuleAdder
draws + Rule / the type buttons in profileSetting-<name>-rule-add. The
lock reason textbox (profileSetting-<name>-lock-reason) appears beside
the switch while it is on (switch OnChange). Wizard lock tag reads
"Locked by <layer>" with the reason as a caption ($lockRules). 1773 tests.

2026-12-20 (WP11 slice 2, UI): editor fields carry PolicyTypes,
PolicyChoices, Rules (by type); a pseudo field memoryLeftMB (Kind
Computed) closes step 8. Show-SqlWizardAppProfileEditor draws the Locked
switch (profileSetting-<name>-lock) and either the rule box
(Show-SqlWizardAppPolicyRuleBox, IDs profileSetting-<name>-rule-<Type>,
-min/-max/-values/-reason) or a + Rule button that draws it with
Set-UDElement; Get-SqlWizardAppProfileEditorPolicy reads them (an element
not drawn reads empty); Set-SqlWizardAppProfileSetting -Policy passes
them on. Join-SqlWizardProfileAnswer applies baseline Lock values before
the profiles (origin Baseline), so the wizard shows them read-only and
versions store them. Wizard: $ruleHints chips (Rule: ... (Origin)) in
fieldRow/optionRow, $isForbidden greys out radios/options and unticked
check boxes. Step 10 violations table grouped by rule and value; step 11
alert, Generate disabled without changes and with violations. Lesson:
New-UDTextbox has no -Size (the test stand-ins mirror real signatures,
check with psulocal command_help). 1762 tests. Next: deploy, owner LAB
check (Prod forbids Mixed: spec criterion 4).

2026-12-20 (WP11 slice 1, after WP10 was accepted on LAB by the owner):
policies per plan P34. Rules live in a JSON column Policies on
BaselineProfile and Profile (migration 0009), shape {setting, type
Lock|Range|Required|Forbidden, value (Lock = profile's own value), min,
max, values, reason}. Get-SqlWizardPolicyCatalog (types per setting kind,
virtual memoryLeftMB = MemoryGB*1024 - maxMemoryMB, Range only),
Test-SqlWizardPolicyRule (validation), ConvertTo-SqlWizardPolicyRule
(normalized, sorted; -DropUnsetLock), Get-SqlWizardPolicyViolation
(per node; RuleOrigin/ValueOrigin, Message = reason or sentence). Set-
SqlWizardProfile and Set-SqlWizardBaselineProfile take -Policy; saving
settings alone refreshes Lock values and drops locks whose setting is
gone. Get-SqlWizardDefinitionLayer returns BaselinePolicies and profile
Policies (always live, never in a version's Layers copy). Review adds
Violations, a check row, and CanSave false; Save-SqlWizardAppVersion and
New-SqlWizardPackage (Data['PolicyViolations']) refuse. Fixed: Format-
SqlWizardSettingValue treated a pipeline-wrapped string as pscustomobject
(JSON). ConvertTo-Json -InputObject @(x) already gives an array; adding
-AsArray nests it. 1740 tests. Next: slice 2 UI (step 10 violations
table + Generate disabled, editor Locked switch and "+ Rule" box, wizard
hints, baseline locks read-only), deploy, owner LAB check (Prod forbids
Mixed, spec criterion 4).

2026-12-20 (WP10 look): owner chose from six HTML mockups (scratchpad
mock2, rendered with headless Edge): profile values look A (lock tag with
the profile name next to each field via fieldRow/optionRow -Setting and
$lockTag/$lockedBy; one slim count line per step; step 1 override box
as old crossed out -> new + tag) and review look C (counts + side by side
table). Compare-SqlWizardDefinition -Detail returns SqlWizard.Change
records (Kind, Name, Label, Before, After, From, Note) comparing answers
after profiles; review adds ChangeDetails and LatestSavedAt; text lines
(Changes) still drive HasChanges/CanSave. Owner LAB feedback: red
"removed" rows for cleaned-up own values (Features: Database Engine ->
removed) read as if features went away. Fix: records carry NoEffect
(OwnValue or LaterProfile) and Winner; table and counts show only rows
without NoEffect, the rest become sentences in a grey note "Also cleaned
up, no effect on the server".
2026-12-20 (WP10 slice 3, owner LAB check): step 3 failed: Prod tcpPort
5000 and installSsms true did not apply to SQL-LAB-Contoso-01, because the
definition stored its own tcpPort 1433 and an unticked installSsms=false
(every wizard step stores every field) and the definition won over
profiles. Owner decided: profiles always win (merge baseline, definition,
node, then profiles in layer order) and step 1 offers a cleanup. Built:
Join-SqlWizardProfileAnswer (answers with profile values applied; -Detail
lists Name/Label/Step/Value/Origin/Overridden), draft state AppliedAnswers
and ProfileAnswers, Save-SqlWizardAppDraft skips step values a profile
sets (read-only fields send the shown value) and validates applied answers,
Save-SqlWizardDefinitionVersion and the review validate applied answers,
27 wizard controls disabled via $profileSet, an info box per step lists
profile-set values, step 1 warning box with "Use the profile values" =
Remove-SqlWizardAppProfileOverride (own values removed from the draft only
on that click). 1635 tests; LAB deployed. Next: owner re-checks step 3.
2026-12-20 (WP10 slice 3): profile removal added first (owner: refuse a
profile in use and name the definitions; a3a1350). Slice 3: step 1 has one
select per layer (wizard-profile-<layerId>, value '(none)' = no choice;
OnChange saves step 1 and syncs wizardBody so the side panel follows). The
choice lives in the draft document (`profiles`, list of IDs); a draft from
before keeps DefinitionProfile. Saved versions keep a copy of baseline +
chosen profiles (DefinitionVersion.Layers, migration 0008, which drops and
recreates the W4 update trigger to fill old versions with the values of
that moment). Packages (Get-SqlWizardEffectiveConfiguration) read the copy;
review and draft read live values (Get-SqlWizardDefinitionLayer -CustomerId
-ProfileId, returns Ignored for removed or second-in-layer IDs).
Compare-SqlWizardDefinition lists baseline/profile value and choice
changes, so a profile change is something to save. Add-...VersionRecord
-Layers (mandatory) also resets DefinitionProfile to the version's
profiles that still exist. Gotcha: a new mandatory parameter makes tests
that omit it hang at the input prompt; watch the build log for a stall.
1615 tests; LAB deployed and migrated. Next: owner check, then WP10
acceptance and WP12 (LAB2).
2026-12-20 (WP10 slice 2, plan P33 "layers you combine", owner chose
option A over a nested tree): each customer defines ordered layers
(ProfileLayer: Name, Position) with profiles (Profile: LayerId, Name,
Settings); a definition picks at most one profile per layer
(DefinitionProfile). Migration 0007 moves EnvironmentProfile to layer
Environment and SiteProfile to layer Site (Ids kept; a site name used under
two environments gets "-<Environment>"; CredSsp becomes setting
mediaMode); old tables and InstallDefinition.SiteProfileId stay unused
(SQLite FK). Every profile offers every catalog setting (31: the 30
answers plus mediaMode, a Choice in step 2); catalog -Kind and Layer gone.
Merge-SqlWizardConfiguration -ProfileLayer (list of Origin + Settings,
origin label "Environment Prod"; not -Profile, which collides with
$PROFILE). Get-SqlWizardDefinitionLayer (renamed from the old
Get-SqlWizardProfileLayer) feeds the merge; Get-SqlWizardProfileLayer now
lists a customer's layers. New: New-/Set- (Name, -Move Up|Down)
/Remove-SqlWizardProfileLayer (empty only) and the App wrappers;
Get-SqlWizardAppProfile renamed Get-SqlWizardAppProfileLayer; editor
-Kind Baseline|Profile, route /profile-settings/:profileId, inherited hint
= baseline only. Definitions list column Profiles, step 1 row Profiles.
Build green (1585 tests); deployed to LAB, lab DB migrated (Contoso:
Environment/Prod, Site/Frankfurt). Gotcha: git-bash `sed -i` turns CRLF
.ps1 files into LF; normalize afterwards. Next: owner check of the layers
page, then slice 3 (step 1 picks one profile per layer, mockup 7). Open:
which layer carries WP14 execution modes and WP16 channel/signing keys.
2026-12-18 (WP10 slice 2, redesign): branch renamed to
`phase-2-WP10-slice2` (ai/phase-2-plan deleted locally and on GitHub). LAB
check: customers + Admin group OK, reader view OK; owner rejected the
profile UI (modal label overlap; one dropdown with 30 settings). Mockups
(scratchpad) approved: plan P32 = one editor page per profile
(`/profile-settings/:profileKind/:profileId`, baseline page uses the same
editor) with a card per wizard step, row = label, input, inherited value
and layer, explanation; empty = inherit; Yes/No/Inherit radios; (none) for
fixed-choice lists. Layers offer fitting settings only (catalog `Layer`:
Site = domain, mediaPath, updatePath, engine/agentAccount, sysadminGroups,
tlsThumbprint; Environment = the other 23; Baseline = all 30). New:
Get-SqlWizardAppProfileEditor, Get-SqlWizardAppProfileEditorInput,
Show-SqlWizardAppProfileEditor, Set-SqlWizardAppProfileSetting -Values;
Get-SqlWizardAppProfile adds SettingCount/SettingSummary; Show-...Setting
Table/Dialog removed. Owner check 2: overview, site editor, baseline, and reader view OK; the
Setup media select in the new-environment dialog confused, so adding asks
only for the name and the media mode (Copy/CredSsp) is a radio row at the
end of the environment editor's step 2 card (editor.MediaMode, saved with
Set-SqlWizardAppProfile); the chip shows only for CredSSP. Pester gotcha: a mock of a real PSU command runs in
the module scope and its parameters (New-UDCard -Title) shadow the
caller's variables in child scriptblocks; avoid such names. Next: deploy
to LAB, owner check, then slice 3.

2026-12-18 (WP10 slice 2): user moved customer pages out of Administration
(MSP area) into a new menu group Customer (plan P29-P31, draft 0.6). Done:
Admin permission (migration 0006, CustomerRole rebuilt; Admin counts as
Author; Get-SqlWizardCustomerAccess -Administered; customer.CanAdminister),
optional -AdminGroup on New-/Set-SqlWizardAppCustomer, pages
30-Profiles.ps1 (Customer > Profiles at /profiles with $Session customer
selector only for >1 customer; Administration > Baseline profile at
/baseline-profile). Shared UI is in exported Show-SqlWizardAppProfileSetting
Table/Dialog because PSU click handlers run in other runspaces (never call a
page scriptblock variable from a handler). Build green, 1487 tests. Next:
LAB check of the pages, slice 3 (site choice in step 1), LAB2 (approved).
Not yet: removing an Admin role (only via PSU), Customer > Software (WP17).

2026-12-18 (WP10 slice 1): profiles data layer on `ai/phase-2-plan`:
Test-SqlWizardProfileSetting (runs Test-SqlWizardDefinition on the
subset, keeps errors of set fields), Get-/New-/Set-SqlWizardProfile,
Get-/Set-SqlWizardBaselineProfile, Test-SqlWizardValue kind ProfileName,
migration 0005 (UpdatedAt/UpdatedBy). Build green, 1337 tests. Plan WP10
row moved execution modes to WP14 and channel to WP16. Next: slice 2 =
app functions + Administration > Profiles page; slice 3 = step 1 site
choice; then LAB check. LAB2 still needs the user's OK.

2026-12-18 (release): 0.2.0 released (tag v0.2.0 on 1c539df) to the
PowerShell Gallery and GitHub Releases, with the preview 0.2.0-preview0001
before it; changelog PR #2 merged (b72effe); branches ai/ci-release and
updateChangelogAfterv0.2.0 deleted. Logo (assets/, IconUri) and the new
user README (old one in docs/administration-guide.md) are in 0.2.0.
Phase 2 plan draft 0.5 on `ai/phase-2-plan` (user: work stays on this branch, no merge to main)
(docs/plan/phase-2-extend-plan.md): WP10-WP19, decisions P16-P27
proposed, open questions Q2-1 to Q2-5 for the user. Next: user answers
the open questions and confirms the decisions, then WP10 (profiles page)
and LAB2 / WP12 (step library) in parallel. Note: every push to main that
changes more than CHANGELOG.md publishes a Gallery preview.

2026-12-18 11:40: WP9 slice 4 main case PASSED on LAB with
WP8-Gmsa-v3-F481CCCB95A1 (offline install, restart wait, rerun no change,
6/6 tests). 12:20: older-SSMS case passed too (A CA12916B3F73 installs 22.12.1, B
31DE81AA1F8B updates to 22.13.2, rerun no change). WP9 DONE; every phase 1
acceptance row is passed. Default routes on SQL2 and RUN1 restored.
SQL2 now has SSMS 22.13.2. Next: user OK to merge ai/wp9-ssms, then the
phase 2 plan document.
SQL2 and RUN1 still without default route (restore afterwards).

2026-12-18 (later): user design decision for SSMS: no path in step 8 (check
box only), no SSMS install files in any package or on PSU; each customer
keeps the layout on its own share (Customer.SsmsLayoutPath, migration 0004,
set on the Software page) and the page offers a per-customer script that
downloads the bootstrapper, checks the signature and builds/refreshes the
layout. `ssmsPath` is a retired answer (`Get-SqlWizardAnswerName -Retired`).
First LAB run of WP8-Gmsa-v2-EE2D4BF09664: SSMS install offline worked,
but SQL (gMSA) started 2 min after the 3010 restart, so end-state tests
failed; fixed with `Wait-SqlInstallInstanceService` after restarts.
SQL2 and RUN1 still have NO default route (restore after the rerun:
New-NetRoute 0.0.0.0/0 via 192.168.120.1 on 'SqlWizardLab 0'). Next: user
sets the customer's share, regenerates, I revert SQL2 and rerun.

2026-12-18: WP9 slices 2 (app) and 3 (package) built on `ai/wp9-ssms`,
build green (1223 tests). Page Tool archives renamed Software (`/software`)
with SSMS card (`Get-/Set-SqlWizardAppSsmsVersion`, table
SoftwareRequirement, migration 0003). Step 8 `installSsms`/`ssmsPath`.
Generate writes `ssmsRequiredVersion` per node, stops without one when SSMS
is chosen. Package step `ManagementStudio` (not `Ssms`: PSScriptAnalyzer
plural-noun rule) + Prerequisite layout/root checks + PEM PCA 2024 cert in
`Certificates/`. New step report hook `Get-SqlStep<Name>Report` → result
`Report`/`Attention` (not counted as change). Next: deploy to PSU1, slice 4
LAB acceptance (user sets the version on Software, definition with layout
`\\SQLLabPSU1\Media\SSMS\22.13.2`, SQL2 offline via route removal, two
runs; older layout 22.12.1 must stop), then close phase 1 and write the
phase 2 plan.

2026-12-17: WP8 slice 4 (optional tools) done and merged into `main`:
admin page Tool archives (GitHub download, upload, GitHub
version column), packages carry `Tools/<Tool>.zip`, Generate stops on a
missing archive. `WP8-Virtual-v6-BA2FE55FEEF1` passed offline on LAB (RUN1
github.com blocked in hosts and no cached sp_WhoIsActive; run 1 installed
WhoIsActive from the package, run 2 no change, 6/6; block removed). Next:
WP9 SSMS on `ai/wp9-ssms` (decision in spec Q36/Q37 and plan WP9; slice 1 =
LAB facts), then close phase 1 (acceptance table) and write the phase 2
plan. sa secret (SecretManagement) still parked.

Older notes below are history.

WP6 on `ai/wp6-app-pages`, slice 1 done (not merged): exported app commands
`Get-SqlWizardAppCustomer`, `Get-SqlWizardAppDefinition`,
`New-SqlWizardAppCustomer` (user from caller `$User`/`$Roles` via
`Get-SqlWizardCallerContext`), customer admin page `10-Customers.ps1`
(Administrator only), start page with definitions; app migrates the DB at. Build green, 669 tests.

Fixed on LAB PSU (2026-12-15): the app did not start ("module could not be
loaded"). Cause: PSFramework.dll method signatures use System.Data.SqlClient,
which PSU's PowerShell 7 host does not ship. The manifest no longer has
RequiredModules; `prefix.ps1` loads the bundled `lib\System.Data.SqlClient.dll`
when needed and imports PSFramework (`Data/AppDependencies.psd1`). App starts on
LAB. LAB check of slice 1 passed. Pages now follow the spec mockups (docs/spec/images) for the phase 1 scope; start page buttons are disabled placeholders until slice 2. Next: slice 2 (wizard steps).

P15 confirmed and built: customers are only deactivated/reactivated
 (Disable-/Enable-SqlWizardAppCustomer, migration 0002); deployed to LAB and
 checked by the user.

WP6 slice 2 checked by the user on LAB; slice 3 (steps 4, 5, 6, 8) built; after the user's review volumes moved from step 1
 to a per-node volume table on step 5 (spec mockups), memory accepts units,
 step 8 shows defaults per field and as placeholders; 64 KB allocation
 check (answer checkAllocationUnit, PreInstall step AllocationUnit, warns only);
 lookup fails on LAB with Access is denied (PSU = LocalSystem = SQLLABPSU1$ has
 no rights on nodes): lab/Grant-SqlWizardNodeLookup.ps1 written, NOT run - waiting
 for the user's go; deployed, not yet checked: wizard page
 `20-Wizard.ps1` (`/wizard/:definitionId`, own step bar, steps 1-3, draft
 saved on Next/Back/Save draft, Next gated by step validation via
 `Save-SqlWizardAppDraft -NextStep`), start page '+ New definition' and name
 links, navigation via `-LoadNavigation`. Unverified PSU behaviour: relative
 `Invoke-UDRedirect`, `New-UDListItem -Href`, checkbox `checked` from
 `Get-UDElement`, `Session:` scope state, endpoint variable capture in loops.
 Next: slice 4 (review with diff, save version, generate, download).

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
- CI is GitHub Actions (`.github/workflows/ci.yml`, repo github.com/constantinhager/PowerShellUniversal.Apps.SQLDashboard, public, MIT): main push = Gallery preview + GitHub prerelease, `v*` tag = full release + changelog PR. Secrets `GitHubToken`/`GalleryApiToken` set by the user (never through chat).

## Decisions confirmed 2026-12-13

- Setup as SYSTEM in a scheduled task stays (plan P14).
- PSFramework confirmed; modules use minimum versions, Pester pinned (P13).

## Next step

WP6 slices 1 to 4 checked by the user and merged into `main` (2026-12-16);
Contoso is the second customer on LAB; the node lookup works on LAB. Next:
slice 5 on `ai/wp6-slice5`: isolation and Reader checks done (tests and
LAB, 2026-12-16), Edit groups, Clone, and the SQL Server versions
admin page added; the N3 timing test passed on LAB (2026-12-17,
highest 95th percentile 53 ms), which closes WP6. The user checked
slice 5 (menu group, spec pictures) and it is merged into `main`
(2026-12-17). WP7 slice 1 on `ai/wp7-delivery`: daily backup (script and
schedule), data folder ACL, file share feed install with the N8 file check,
README install/backup/remove; checked by the user on LAB (Manage > Modules
finds the module with `*SQLDashboard*`) and merged into `main` (2026-12-17,
fast-forward 002ef9c). WP7 slice 2 on `ai/wp7-azure`: ACR and Azure Artifacts passed
on LAB; the ACR resource group is deleted; the Artifacts feed
`constantinhager/sqlwizard/sqlwizard` stays, PAT in the local vault
`SqlWizardLocal` (secret `SqlWizardArtifactsPat`). WP7 done and merged. WP8 slice 1 done on `ai/wp8-lab-install`
(lab prepared, checkpoints BeforeWP8). WP8 slice 2 done (2026-12-17):
WP8-Virtual-v2 (SQL1, VA, port 14330) and WP8-Gmsa-v1 (SQL2, default,
sqlsvc2$) both pass (run 1 installs, run 2 changes nothing, 6/6 end-state
tests, no secret); results in lab\results\wp8. WP8 slice 3 done
(2026-12-17): Spn step fails on an SPN held by another account, warns on
missing rights; failed run ends its checkpoint; Prerequisite port check;
wizard step 6 Check in AD; all checked on LAB. Merged into main
(fast-forward, 162a4d1; no remote) and BeforeWP8 checkpoints deleted
(2026-12-17, user OK). Open before closing phase 1: the OptionalTool step
(step 8 tools) was never run on LAB, and no acceptance criterion or later
phase covers it; it calls Install-Dba* without -LocalFile, so it downloads
from GitHub at run time (conflicts with N5, offline). Proposed WP8 slice 4;
waiting for the user. Then close phase 1 and write the phase 2 plan. The sa secret on the run host
(SecretManagement vault) waits (user, not now).

Wizard page rebuilt on the mockup layout (2026-12-15): form left (label/field/note
 rows, HTML tables), no script preview (user: not needed); info
 panel only on step 1 (layers) and step 5 (volume check); step bar with numbered circles
 for all 11 steps; check boxes and radios in label/control columns ($optionRow); dynamic fields via radio OnChange
 -> save draft + Sync wizardBody; collations from Data/Collations.txt. Checked by the user.

WP6 slice 4 (2026-12-15): steps 10 and 11 built (Get-SqlWizardAppReview,
 Save-SqlWizardAppVersion, New-SqlWizardAppPackage, Get-SqlWizardAppPackage;
 private Get-SqlWizardReview, Get-SqlWizardProfileLayer,
 Compare-SqlWizardDefinition). Steps 10/11 never save step input ($savesInput).
 Next: user checks on LAB, then merge ai/wp6-app-pages into main (user's
 condition), then slice 5 (versions page, clone, N3 timing, isolation checks).
