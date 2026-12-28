# Phase 2 plan: extend

This plan breaks phase 2 of the
[SQL Install Wizard specification](../spec/sql-install-wizard-spec.md) into
ordered work packages with exit criteria. It is written for the engineers who
build phase 2 and the reviewer who accepts it. The specification stays the
source of truth; this plan only decides order, scope cuts, and how each part
is proven. It continues the
[phase 1 plan](phase-1-standalone-mvp-plan.md), whose decisions P1 to P15
still hold.

| Field | Value |
| --- | --- |
| Status | Draft 0.9: decisions P16 to P37 confirmed; WP10 and WP11 accepted on LAB 2026-12-20 |
| Date | 2026-12-20 |
| Specification | Draft 0.15 |
| Phase | 2, extend |
| Starts from | Release 0.2.0 (phase 1, accepted on LAB 2026-12-18) |

## Contents

1. [Starting point](#starting-point)
1. [Scope](#scope)
1. [Plan decisions](#plan-decisions)
1. [Open questions](#open-questions)
1. [Roles](#roles)
1. [Work packages](#work-packages)
1. [Data schema for phase 2](#data-schema-for-phase-2)
1. [Package changes](#package-changes)
1. [Test strategy](#test-strategy)
1. [Phase 2 acceptance](#phase-2-acceptance)
1. [Risks](#risks)

## Starting point

Release: merging a work package to `main` publishes a 0.3.0 preview (0.3.0-preview0003 holds WP10 to WP15). The owner decided on 2026-12-25 not to release 0.3.0 between work packages: 0.3.0 follows the phase 2 acceptance (WP19).

Phase 1 is released as 0.2.0 on the PowerShell Gallery and GitHub. It
delivers the standalone wizard (steps 1 to 6, 8, 10, 11), the generator, the
orchestrator with 15 built-in steps, customer roles, the SQL version and
Software admin pages, SSMS from a customer layout share, and the release
pipeline. Phase 1 left these hooks for phase 2:

- The tables `Step`, `StepVersion`, and `StepSelection` exist, filled only
  with built-in steps; `Step.OwnerTeam` is `SQL` everywhere.
- Every built-in `step.psd1` already declares `OwnerTeam` and
  `ExecutionModes`, which today is always `Execute`.
- The merge engine records the layer of every value, which a policy
  violation needs to name its layer (P2).
- Environment and site profiles exist in the schema (`EnvironmentProfile`,
  `SiteProfile`), and the merge engine reads them, but nothing creates
  them: `InstallDefinition.SiteProfileId` stays empty, so phase 1
  definitions merge only the baseline, definition, and node layers.
- The step contract (`Test-`, `Set-`, optional `Applicable` and `Report`
  functions; `Scope = 'EveryNode'`; `Idempotent = $true`) is the contract
  custom steps must meet.
- Every package run already collects each node's SSMS version and whether it
  is older than the required version (WP9), but only in its own logs.

## Scope

Phase 2 delivers the specification's second delivery phase: step modules,
policies, handoff mode, the owner team page, and the direct and manual
verification channels. It stays on the standalone topology.

### In scope

- An admin page for environment and site profiles per customer: settings,
  media mode, verification channel, and the execution mode per owner team.
- Policies of the types Lock, Range, Required, and Forbidden on the baseline
  and environment profiles; a violation blocks **Generate**, and step 10
  names the policy and the layer (spec criterion 4).
- The step library: import a step module version from a registered
  PSResourceGet repository or a folder source, validate it, record name,
  version, and hash, enable it per customer, deprecate and retire it
  (criterion 6). The library starts with one disabled sample step (Q7).
- Wizard step 9: pick, order, and parameterize custom steps; the form comes
  from the step's typed `Parameters`.
- The package runs custom steps like built-in steps, including `DependsOn`,
  `RequiresReboot`, and `Scope = 'FirstNode'`.
- Execution modes `Execute`, `Verify`, and `Handoff` per owner team and
  environment. Handoff steps put `prerequisites/requests.md` and the
  owner team's scripts into the package (S1, S2).
- A prerequisites stage in the package: Test only, no change while a request
  is open, and a check-only switch that writes a signed result file
  (criterion 9, with the run host in place of the pipeline).
- Built-in handoff steps for the AD team: create the gMSA with its
  `PrincipalsAllowedToRetrieveManagedPassword`, and register the SPNs.
- Prerequisite requests with their lifecycle, owner teams with their PSU
  roles, and the owner team page (spec Owner team page).
- The direct channel (scheduled every 15 minutes and on demand) and the
  manual upload channel with signed results (V1 to V5, criteria 10 and 16).
- Node inventory as a signed result: SSMS version, tool versions, and SQL
  Server build per node, uploaded by hand and shown per customer.
- A required SSMS version per customer, overriding the global one.
- Role members by Windows group, OpenID Connect group claim, or name, so
  an MSP outside the customer's AD can assign people (P28).
- Email when every request of a definition is `Verified` or `Attested`
  (Q24).

### Out of scope

| Item | Phase |
| --- | --- |
| Step 7, WSFC, FCI, AG; `Scope = 'Cluster'`; handoffs for CNO, VCO, IP addresses, DNS | 3 |
| Publish, pipelines, pipeline verification channel, `Publisher` role | 4 |
| Ticket connectors and callbacks, the `TicketOpen` state | 5 |
| Verification relay, registration tokens O1 to O3, scheduled inventory between runs, also collected by PSU at sites with the direct channel (P59) | 5 |
| Microsoft Teams webhook | Later (Q24) |
| SQL Server backend for the app's data | 5 |

## Plan decisions

These decisions are not in the specification, except P24, which refines
spec rule V2. The owner confirmed all of them on 2026-12-18.

| # | Decision | Why | Status |
| --- | --- | --- | --- |
| P16 | A customer's profiles (since P33 in layers the customer defines) are edited on **Customer > Profiles** (P29); the global baseline on **Administration > Baseline profile**. Profile settings use the same answer names and validation as the wizard | Policies and execution modes live on profiles, and phase 1 has no way to edit them | Confirmed |
| P17 | A policy is data, never code: a setting name, a type, and a value, list, or range, plus a message. The engine evaluates it on the effective configuration of every node after the merge | No script runs inside the app's process; policies stay reviewable and testable as table rows | Confirmed |
| P18 | The app never imports or runs code from a step module. It reads `step.psd1` with `Import-PowerShellDataFile`, checks each script with the PowerShell parser and PSScriptAnalyzer, and copies the files into its step cache. Only the package runs step code, on the run host | A step module is third-party code; keeping it out of the PSU process keeps the app and other customers' data safe | Confirmed |
| P19 | The step cache is `%ProgramData%\SqlInstallWizard\steps\<Module>\<Version>`, under the data folder's ACL; a cached version is never changed, only retired | Rule G2: an old definition version regenerates the same package from the same files | Confirmed |
| P20 | Phase 2 runs custom steps with `Scope` `EveryNode` or `FirstNode`; `Cluster` waits for phase 3 | Standalone definitions have no cluster | Confirmed |
| P21 | Without a pipeline, the package itself is the gate: `Install-SqlServer.ps1` runs the prerequisites stage first and stops with exit code 2 and the list of open requests when one is not fulfilled; `-CheckOnly` runs only that stage and writes a signed result file | Matches the spec's pipeline flow (S1) on the run host of P8, so phase 4 only moves the same stage into a pipeline job | Confirmed |
| P22 | Owner teams are optional and defined per customer (for example `AD`, `Network`). A customer without owner teams works as in phase 1: every step runs as `Execute` or `Verify`, and the profile page offers `Handoff` only for a team that exists. Adding a team creates the PSU role `<Customer>-OwnerTeam-<Team>` (P9), whose members are set as in P28; removing a team without open requests removes its role | Many customers, above all small ones and MSP customers whose MSP holds every right, need no handoff at all; roles exist only where a team does | Confirmed |
| P23 | The direct channel is offered only for a site whose PSU host sits in the customer environment with line of sight to its domain; the profile page tests an AD query when an administrator chooses it. It runs only checks that ship with the app (gMSA exists and its retrieval principals, SPN holder), over LDAP (System.DirectoryServices) as the PSU service account (the `ActiveDirectory` module fails in the PSU host: its web service client `System.ServiceModel.NetTcp` is not loaded, LAB 2026-12-27); checks of custom steps are verified by the package's check-only run and the manual upload. MSP customers without line of sight use the manual channel until the pipeline channel (phase 4) and the relay (phase 5) | Follows P18: no step module code in the PSU process; the PSU service account reads AD without extra rights; nothing connects into a customer network | Confirmed |
| P24 | Results are signed with HMAC-SHA256 per environment and channel, as spec rule V2 says. For the manual channel, the profile page creates the key and shows it once to an administrator, who stores it in the run host's SecretManagement vault under a fixed name; the key never travels by email or ticket (O1). PSU keeps it in its secret vault. A key is valid for 90 days. The profile page shows for every key when it was created and when it expires, with the days left; from 14 days before the expiry it shows a warning, also on the start page for administrators, and sends one email when mail is set up (P27). Rotating creates a new key, shown once; PSU accepts the old key for 7 more days, but never after its expiry. PSU refuses results signed with an expired key and keeps nonces for 24 hours plus a margin, so a replay is refused (V3) | The owner prefers the shared key, shown once, to a key pair (decision 2026-12-18); a visible expiry makes the manual rotation hard to miss | Confirmed |
| P25 | Node inventory travels as a signed result of the type `Inventory`, written by every package run next to its logs and uploaded on the owner team page or the new inventory view | One format, one validation path, and the same route the relay takes in phase 5 (Q37) | Confirmed |
| P26 | The required SSMS version can be set per customer; without one, the global version on the Software page applies. No version per environment | Customers update SSMS at different speeds; the package already records one required version per node (answer to Q2-5) | Confirmed |
| P27 | Email goes through an SMTP server set by an administrator (`SqlInstallWizard.Mail.*` settings: server, port, STARTTLS, sender, optional credential by secret name) with .NET `SmtpClient`; without settings, the app shows the notice on the start page only. LAB2 adds a test SMTP server; a mail server for customers is still to be chosen | PSU has no mail service for apps, and no mail server exists yet (answer to Q2-4) | Confirmed |
| P28 | Every role the app creates (`<Customer>-Reader`, `-Author`, `-StepMaintainer`, `-OwnerTeam-<Team>`) has a member list that mixes three kinds: a Windows group (`DOMAIN\Group` or SID), for a PSU host that sees the customer's or the MSP's directory; a group claim of the OpenID Connect provider PSU signs in with, such as an Entra ID group object ID in the `groups` claim; and single users by the name PSU signs them in with (`DOMAIN\user` or the user principal name). The customer access check (spec A6) grants a role when any member matches the signed-in user, so an MSP that is not in the customer's AD assigns its own staff by name or by Entra ID group. The app's base role `SqlWizard-User` still needs a PSU role mapping for the same people; the customers page shows the PSU setting to copy | The MSP perspective: an MSP's PSU is rarely joined to the customer's AD, and phase 1 accepted only one group per role (owner's request 2026-12-18) | Confirmed |
| P29 | The navigation separates the MSP from its customers. **Administration** holds only what applies to every customer and is shown to the PSU role `Administrator`: customers, SQL Server versions, the baseline profile, the step library, and the software catalog (tool archives, the global SSMS version, and the per-customer software of customers the MSP manages, P31). A new menu group **Customer** holds the pages of one customer: profiles, and software when the customer manages it. A member of one customer sees only that customer and no selector; a selector appears only for someone with roles in several customers, such as MSP staff, and for `Administrator` | The owner's request 2026-12-18: Administration is the MSP's area; customer pages belong to the customer | Confirmed |
| P30 | A new role `<Customer>-Admin` holds the permission `Admin`, above `Author`: it changes its own customer's profiles, their policies (WP11), and, when the customer manages its software (P31), its software settings; it also has every Author right. The role is optional: the customers page creates it only when an administrator names its members, because a customer fully run by the MSP needs none. `Administrator` keeps every right on every customer | The owner's choice 2026-12-18; customers that run their own SQL standards need no MSP ticket for a profile change | Confirmed |
| P31 | Each customer records who manages its software: `MSP` (default) or `Customer`. With `Customer`, **Customer > Software** lets its `Admin` role set the required SSMS version (P26), the SSMS layout share with its script, and the community tool archives its packages use, which replace the MSP's archives for that customer. With `MSP`, the customer has no software page, and the MSP sets the same values for the customer under **Administration > Software** | The owner's answer 2026-12-18: the page is needed only when the customer decides about its software | Confirmed |
| P32 | Each profile has its own editor page with one card per wizard step and a row per setting: the label, the input, the value the field inherits and from which layer, and a one-line explanation; one Save writes the whole profile. An empty field inherits; a yes-or-no setting offers Yes, No, and Inherit; a list of fixed choices offers (none). Adding a profile asks only for its name and then opens the editor. P33 replaced the fixed environment and site layers: every profile offers every setting, and the setup media access (copy to the node, the default, or CredSSP) is the ordinary setting `mediaMode` of step 2 | A list of all 30 settings in one dropdown gave no guidance on what to set where; the step cards follow the wizard the user already knows | Confirmed |
| P33 | Each customer defines its own **profile layers** in merge order, for example Environment, Application, and Site, and its Admin role adds, renames, moves, and removes them (only an empty layer can be removed). Each layer holds named profiles, such as Prod and Dev or ERP and CRM, and every profile offers every setting; the Admin role adds, renames, and removes profiles, and removing a profile that definitions use is refused with their names (decision 2026-12-20). A definition picks at most one profile per layer in step 1; the choice belongs to the draft, and a saved version keeps a copy of the baseline and of its profiles' settings (migration `0008`), so its package never changes when a profile changes later; step 10 lists profile changes since the latest version, which a new version picks up (decision 2026-12-20). The merge runs baseline, definition, node, then the chosen profiles in layer order, so what a chosen profile sets always wins; the wizard shows such a field read-only with the profile's value, and step 1 lists the definition's own values a profile overrides with **Use the profile values** to remove them (decision 2026-12-20, after the owner's LAB check). Step 10 names the origin of a value as layer and profile, for example Environment Prod. The editor shows the baseline value under each field; what the other layers add depends on the definition. Migration `0007` turns the environment profiles into the layer Environment and the site profiles into the layer Site, keeps their IDs and the definitions' choices, and moves the CredSSP media mode into the setting `mediaMode`; a site name used under two environments gets the environment's name appended. Settings that later work packages planned on the environment or the site (execution modes WP14, verification channel and signing keys WP16, policies) attach to a profile; which layer carries them is decided when that work package starts | Fixed layers forced a customer that only works with environments to leave the accounts unset, and could not express that Prod and Dev both serve the application ERP; layers the customer combines cover both without a tree to nest | Confirmed |
| P34 | Policies are stored with the profile that owns them: a JSON column `Policies` on `BaselineProfile` and `Profile` (migration `0009`) replaces the planned `Policy` table, and the profile editor saves rules and values with one Save. A rule names a setting, its type, and its bounds or values, plus an optional reason that step 10 shows; without a reason the app writes the message. **Lock** is a switch on a value the profile itself sets and keeps that value, also when a later layer or the definition changes it. **Range** (minimum, maximum, or both) applies to whole-number settings and to the computed `memoryLeftMB`, the node's memory minus max server memory. **Required** needs a value. **Forbidden** lists choices, list items, or account types; the wizard greys them out. Policies are always today's rules: the review, saving a version, and **Generate** evaluate the current rules of the baseline and of the chosen profiles, also on a version saved before a rule changed. A violation blocks saving a version and **Generate**; a draft can always be saved | The owner's choices 2026-12-20, made from mockups of every rule type; a rule belongs with the value it guards and shares the profile's permission and change record, while a separate table would need both again | Confirmed |
| P35 | `<Customer>-StepMaintainer` is a role of its own next to the levels Reader, Author, and Admin, not a level among them: it enables, deprecates, and retires step versions for its customer and also reads that customer, so a maintainer sees which definitions use a step before retiring it. A person can be a step maintainer without being an author | The owner's choice 2026-12-23 | Confirmed |
| P36 | A step module version an administrator imports is available to every customer but enabled for none; the customer's step maintainer enables it. A customer without a row for a step has it off | Third-party code reaches a customer's packages only with that customer's consent (owner's choice 2026-12-23) | Confirmed |
| P37 | The sample step (Q7) ships with the app as the module `SqlInstallSteps.Sample` and is imported on first start like any other version. It is a harmless real step that a step maintainer may enable for testing, and it serves as the template for a team's own step module | The owner's choice 2026-12-23 | Confirmed |
| P38 | Wizard step 9 shows every phase in run order: the built-in steps grey for orientation, each custom step enabled for the customer with a checkbox, and a ticked step opens its mode and parameters in place (mockup A). A step that does not fit the topology shows greyed out with the reason | The author sees where a custom step runs between the built-in ones without a second list to keep in step | The owner's choice 2026-12-23 | Confirmed |
| P39 | The order of custom steps inside a phase comes from the manifest's `Order`; the author does not reorder them. `DependsOn` is always enforced | The step maintainer knows the dependencies; nothing in the wizard can break them | The owner's choice 2026-12-23 | Confirmed |
| P40 | A definition keeps the step version it pinned. When a newer version of a chosen step is enabled for the customer, step 9 shows a banner with **Use <version>**; parameters with the same name keep their values and new required ones must be filled. A retired or turned-off version blocks saving until it is removed | Regenerating a definition reproduces its package; moving to a new step version is a visible decision of an author | The owner's choice 2026-12-23 | Confirmed |
| P41 | Step 10 lists the chosen custom steps in run order with version, mode, parameters, and owner team, colours added, changed, and removed rows like the other changes, and blocks on a missing required value with a link to step 9 | One review for every change of a version | The owner's choice 2026-12-23 | Confirmed |
| P42 | WP14 brings the owner teams of a customer as names only, on the card **Owner teams** of Customer > Profiles (migration `0013`): the customer's Admin adds, renames, and removes them; `SQL` is always there and always runs as `Execute`, because it runs the package. Removing a team that a profile sets is refused with the profile names. WP15 adds the role `<Customer>-OwnerTeam-<Team>` and the owner team page (P22). A step whose `OwnerTeam` the customer has not added behaves as today | Execution modes per team need the teams before the requests of WP15 do (owner's choice 2026-12-25) | Confirmed |
| P43 | Every profile of every layer may set an execution mode per owner team, on the last card of the profile editor, **Execution modes per owner team**: not set, `Execute`, `Verify`, or `Handoff`. The baseline is `Execute`, and the later layer wins, as for every setting (P33); a saved version keeps the modes with its profile copy | One merge rule for everything a profile sets (owner's choice 2026-12-25) | Confirmed |
| P44 | When a profile sets the mode of a step's owner team, it wins over the mode chosen in step 9, which shows it read-only with its origin, for example Environment Prod; without one, step 9 chooses as in WP13. A step that does not offer the mode the profile sets blocks step 10 with the modes it offers. The built-in steps take only the profile's mode | Profiles always win, as for the settings (owner's choice 2026-12-25) | Confirmed |
| P45 | The prerequisites stage (P21) runs Test of every `Verify` and `Handoff` step of the phases Validate and PreInstall on every node before anything changes; while one is open the run stops with exit code 2 and the list of open requests. A `Verify` or `Handoff` step of a later phase still waits in its place, as in WP13, because its check may need the installed instance. `-CheckOnly` runs only the stage and writes its result file to `results/`; WP16 signs it | Only what can exist before the install can be checked before it (owner's choice 2026-12-25) | Confirmed |
| P46 | The built-in step `GmsaAccount` (PreInstall, once, team `AD`) checks over LDAP that every gMSA of the definition exists and that every node may retrieve its password, and in `Execute` creates it or adds the missing nodes with the AD module of the run host, in the new setting **gMSA OU** (default: the Managed Service Accounts container). `Spn` 2.0.0 moves to PreInstall with team `AD`: it derives the SPNs from the node names, port, and instance and checks them over LDAP, so it needs no installed instance. The package carries `prerequisites/requests.md` with one section per team, and `prerequisites/Request-<Team>.ps1` with plain commands the team reviews and runs with its own rights; the app writes them for the built-in steps, and fills a custom step's `RequestTemplate` and optional `Request.ps1` template by text substitution only (P18). An *access denied* in `Execute` names `Handoff` for the team as the remedy | The checks must pass before the install; a team reviews commands, not a module | Decided during WP14 design, owner informed 2026-12-25 |
| P47 | A prerequisite request is created when a package is generated, not when a version is saved: the generator stores one `PrerequisiteRequest` per request it writes into `prerequisites/requests.md` (team, step, the objects as canonical JSON, and the request's section of requests.md and of `Request-<Team>.ps1`), linked to the package. The package carries it, so `Created` and `Sent` are written together, each as a `RequestEvent`. A saved version without a package creates no request | A version that is never generated must not give an owner team work | Owner's choice 2026-12-25 (mockups mock7) |
| P48 | Generating a package of a newer version compares its requests with the definition's requests that are neither `Cancelled` nor `Verified`, by team, step, and objects: the same request moves to the new version and package and keeps its status and timeline; one the new package no longer has becomes `Cancelled`, naming the version; a new one is created. Generating the same version again changes no request. `Verified` requests are never cancelled | An attested gMSA is not asked for again when only the memory changed | Owner's choice 2026-12-25 |
| P49 | The identity group of an owner team is set on the card **Owner teams** by the customer's Admin or `Administrator`: saving it stores a `CustomerRole` with the permission `OwnerTeam` and the team, and creates the PSU role `<Customer>-OwnerTeam-<Team>` mapped to the group, as the customers page does for the other roles; renaming the team renames the role, and removing the team, refused while it has open requests, removes it. A member of only that role sees **Start** and **Customer > Requests** with the requests of that team and customer, and nothing else. The customer's Reader, Author, and Admin see every team's requests on the same page, in step 10, and on the start page | The customer decides who is in its AD team; the SQL team keeps the overview (S3) | Owner's choice 2026-12-25 |
| P50 | **Mark done** is offered to the members of the team's role, the customer's Admin, and `Administrator`. Without a verification channel, which is every customer until WP16, it sets `Attested` with an optional note; the package's prerequisites stage still checks before any change. **Download Request-<Team>.ps1** on the owner team page writes the team's open requests of that version as one script and records the download in the timeline | The customer's Admin may relay a phone confirmation; the run stays the gate | Owner's choice 2026-12-25 |
| P51 | The verification channel (`Manual` or `Direct`) is a profile setting like the owner team modes: any profile of any layer sets it, the later layer wins, and a definition without one uses `Manual`. The profile that sets the channel owns the signing keys of its run hosts, so each environment-like profile has its own keys (V2); with `Direct` the keys sign only the results of custom steps, which PSU cannot check itself (slice 3, 2026-12-27). A key ID travels in the result; the run host stores the key under the fixed secret name `SqlWizardResultKey` | One key per environment and channel (V2) in the generic layer model of WP10; mockup 8-1 | Confirmed (owner, 2026-12-25) |
| P52 | A result names each request by its key (team, step, and objects), not by its ID: the package is hashed before PSU stores its requests and cannot carry their IDs. Content hash plus request key name exactly one request | Follows P47 and P48 | Confirmed (owner, 2026-12-25) |
| P53 | Anyone who sees a request of a package may upload a result for it under Customer > Requests; the signature is the proof, so an accepted file updates the requests of every team it covers and records the uploader in each timeline. A refused file changes nothing, names the failed rule, and is logged with the uploader | Mockup 8-3 | Confirmed (owner, 2026-12-25) |
| P54 | The latest check wins: a passing check sets `Verified`, a failing one sets `CheckFailed` after `Attested`, `Verified`, or `CheckFailed`, and `Checking` while nobody reported the work done (owner, 2026-12-27: not done yet is no failure); the timeline keeps the history | A deleted SPN must show again | Confirmed (owner, 2026-12-25) |
| P55 | Every package run (install, re-run, and `-CheckOnly`) collects an inventory of each node and writes `results\inventory-<time>.json` next to its logs: format `SqlWizardInventory/1`, signed like a check result with the run host's key. Per node it holds the operating system, each SSMS version, and per SQL Server instance the build, edition, update level, and the version of each community tool found in it; a node the run cannot reach is listed with the error. PSU accepts it under the same rules as a check result (V3, including the 24 hours) and keeps the newest inventory per node; an older file than the stored one is logged and changes nothing | One format and one validation path (P25); the 24 hours keep the rules equal for both files (owner, 2026-12-28) | Confirmed (owner, 2026-12-28) |
| P56 | **Customer > Inventory** shows one table with a row per node and instance: SSMS with its flag, instance, SQL Server build, tools, and when and by which package the inventory was collected, with a filter **Needs attention**. The SSMS flag compares with the version the customer requires today, not the one in the package: `Current`, `Older than <version>`, `Out of support` for an earlier major version, `Not collected` for a node the run could not reach. The start page warns the customer's roles and `Administrator` about nodes that need attention. **Upload result** on Customer > Requests and **Upload inventory** on Customer > Inventory open the same dialog, which reads the format of each file | The owner chose the table (mockup 2A) over node cards, 2026-12-28 | Confirmed (owner, 2026-12-28) |
| P57 | Administration > Customers sets per customer **Software managed by** `MSP` (default) or `Customer`; switching keeps the values. Customer > Software (shown to the customer's `Admin` role when the customer manages its software) and the per-customer table on Administration > Software (an Administrator edits every customer there, also one that manages its software; owner, 2026-12-28) set the same values: the required SSMS version (own, or follow the global one), the layout share with its script, and per community tool an own archive that replaces the MSP's for that customer's packages | Mockups 4 and 5 (owner, 2026-12-28) | Confirmed (owner, 2026-12-28) |
| P58 | An inventory gets old: a node whose newest inventory was collected more than 30 days ago shows the flag `Not refreshed for <n> days` and counts under **Needs attention** and on the start page, whatever its SSMS flag. WP18 adds an email that lists the nodes needing attention per customer | The SSMS flag alone keeps showing `Current` for an inventory nobody refreshed; the email makes the warning reach people who do not open the app (owner, 2026-12-28) | Confirmed (owner, 2026-12-28) |
| P59 | PSU does not collect inventories itself in phase 2, also not at sites with the direct channel. Collection by PSU or by the relay on a schedule between runs comes with the outbound collection in phase 5 | One collection route per phase; phase 2 keeps the run as the only collector (owner, 2026-12-28) | Confirmed (owner, 2026-12-28) |
## Open questions

The owner answered all six questions on 2026-12-18.

| # | Question | Answer |
| --- | --- | --- |
| Q2-1 | Is the step library shared by all customers, or does each customer import its own step versions? | Shared. An administrator imports versions; a customer's step maintainers enable, deprecate, and retire them for their customer only |
| Q2-2 | How does the signing key reach the run host for the manual channel, given that keys never travel by email or ticket (O1)? | Shown once to an administrator, who stores it on the run host. The dashboard shows when each key expires (P24). An automatic rotation with a key pair per run host was considered and declined: the owner rates the shared key as more secure |
| Q2-3 | Which handoff steps does phase 2 need beyond gMSA creation and SPN registration? | None; gMSA creation and SPN registration are enough |
| Q2-4 | Is an SMTP relay available to the PSU host on LAB and at the first customer? | Not yet; one is needed. LAB2 installs a test SMTP server, and P27 keeps the server a setting |
| Q2-5 | Is a required SSMS version per environment also needed, or is per customer enough? | Per customer (P26) |
| Q2-6 | Is an Entra ID tenant available where an app registration for the LAB PSU host may be created, to test P28's group claims? | Yes: the owner has a tenant and sets up the app registration for the LAB PSU host when WP20 needs it |

## Roles

Phase 2 adds the role `<Customer>-Admin` (P30) and two of the
specification's customer roles. The app creates all of them inside PSU,
like `<Customer>-Reader` and `<Customer>-Author`, and every one of these
roles takes members as Windows groups, OpenID Connect
group claims, or named users (P28).

| Role | Can do | Created when |
| --- | --- | --- |
| `<Customer>-Admin` | Change the customer's profiles, their policies, and, when the customer manages its software, its software settings; every Author right (P30) | An administrator names its members on the customers page; optional |
| `<Customer>-StepMaintainer` | Enable, deprecate, and retire step versions for the customer | The customer is added, or on first start after the upgrade for existing customers |
| `<Customer>-OwnerTeam-<Team>` | See and fulfil the own team's requests, upload results, mark requests done | An owner team is added on the profiles page; a customer without owner teams has none (P22) |

Only `Administrator` imports step versions, edits the baseline and its
policies, and manages owner teams. Deactivating a customer (P15) removes
these roles too.

## Work packages

```mermaid
flowchart LR
    wp10["WP10 Profiles<br/>admin page, modes"]
    wp11["WP11 Policies<br/>engine, review, block"]
    wp12["WP12 Step library<br/>import, validate, cache"]
    wp13["WP13 Custom steps<br/>step 9, package, run"]
    wp14["WP14 Handoff<br/>modes, requests.md,<br/>prerequisites stage"]
    wp15["WP15 Requests<br/>lifecycle, owner teams,<br/>owner team page"]
    wp16["WP16 Channels<br/>direct, manual upload,<br/>signed results"]
    wp17["WP17 Inventory<br/>SSMS per customer"]
    wp18["WP18 Email"]
    lab2["LAB2<br/>AD team, step feed"]
    wp20["WP20 Role members<br/>groups, claims, users"]
    wp19["WP19 Acceptance<br/>on LAB"]

    wp10 --> wp11
    wp10 --> wp14
    wp12 --> wp13
    wp13 --> wp14
    wp14 --> wp15 --> wp16
    wp20 --> wp15
    wp16 --> wp17
    wp15 --> wp18
    lab2 --> wp12
    lab2 --> wp19
    wp11 --> wp19
    wp17 --> wp19
    wp18 --> wp19
```

WP10, WP12, and WP20 do not depend on each other, so a second engineer can
start the step library or the role members while the profiles page is
built.

| WP | Content | Size | Exit criterion |
| --- | --- | --- | --- |
| LAB2 | Extend the lab: an AD team group and user with the rights to create gMSAs and register SPNs, a SQL deploy identity without those rights, a step module `SqlInstallSteps.Lab` with one real step (for example a Defender exclusion for the data folders) published to the lab feed, a test SMTP server (for example smtp4dev) on the PSU host that keeps every mail for inspection, and a lab user who is in none of the customer's groups | S | The step module installs from the feed with `Save-PSResource`; the SQL deploy identity gets *access denied* on `New-ADServiceAccount` and `Set-ADServiceAccount -ServicePrincipalNames`. **Built 2026-12-23** with `lab/Initialize-SqlWizardLab2.ps1`: both checks pass, also on a second run; the AD objects sit under `OU=SqlWizardLab` (owner's request) |
| WP10 | Profiles (P16, P29, P30, P32, P33): the menu group **Customer** with **Customer > Profiles** for the profile layers and profiles of one customer (migration `0007`), and **Administration > Baseline profile**; the role `<Customer>-Admin` with the permission `Admin` (migration `0006`), offered on the customers page; the profile editor with one card per wizard step and every setting, the media mode included (P32, P33), with the wizard's validation; step 1 chooses at most one profile per layer, and a saved version keeps a copy of its profile values (migration `0008`); migration `0005` records who changed a profile. The execution modes per owner team move to WP14 and the verification channel per site to WP16, because owner teams arrive with WP15 | M | An administrator edits the baseline; a customer's Admin creates, edits, and renames its own profiles, its Authors and Readers only view them, and a member of another customer sees none of them; a member of one customer sees no customer selector; a customer's Admin adds, renames, moves, and removes its layers; step 1 offers one choice per layer and stores it; the merge preview and step 10 show values from the chosen profiles with their layer and name; definitions without profiles keep working; a profile changed after a version was saved does not change that version's package, and step 10 lists the change for the next version. **Accepted on LAB 2026-12-20** (owner: every check passes) |
| WP20 | Role members (P28): a member list per app-created role with Windows groups, OpenID Connect group claims, and named users; the customers page edits it, migrating each phase 1 group into the list; the customer access check matches all three kinds | M | On LAB, a user outside the customer's groups gets Author by name and loses it when removed; a Windows group member keeps working as in phase 1; with the owner's Entra ID tenant (Q2-6), a member of the mapped Entra ID group gets Reader; with PSU signing in through Entra ID on LAB |
| WP11 | Policy engine (P17, P34) and policy editor on the profiles page and the baseline page; evaluation per node after the merge; step 10 lists every violation with policy, setting, value, and the layer that set it; **Generate** and the package API refuse a definition with a violation; the wizard shows locked, limited, and forbidden values before step 10. Slice 1 (data, engine, blocking in the review, version save, and package) and slice 2 (the Locked switch and rule box in the editor, the step 10 violations table, Generate disabled, wizard hints, and baseline locks applied like profile values) are built. **Accepted on LAB 2026-12-20** (owner: Prod forbids Mixed, locks with reasons, rule removal, step 1 cleanup) | M | Table-driven tests cover every policy type on every layer; spec criterion 4 passes with a Prod environment that forbids mixed-mode authentication |
| WP12 | Step library page (P18, P19): register sources (repository name or folder), find and import a module version, validate every step (manifest fields, `Idempotent = $true`, `Test-`/`Set-` functions found by the parser, PSScriptAnalyzer, secret scan), cache, hash, status `Imported`, `Deprecated`, `Retired`; the disabled sample step; `StepMaintainer` role. Slice 1 (migration `0010`, sources, find, validate, import into the cache, the library, the state per customer, the sample module `SqlInstallSteps.Sample` imported on start) is built 2026-12-23; slice 2 (migration `0011` for the role, **Administration > Step library**, **Customer > Steps**, the optional step maintainer group per customer, Retire and Take back of a module version) is built 2026-12-23 and accepted on LAB the same day: the owner imported `SqlInstallSteps.Lab` 1.0.0 from the lab feed on the page without an app restart and enabled its steps for Contoso | L | Importing `SqlInstallSteps.Lab` 1.0.0 from the LAB feed makes its step available without an app restart (spec criterion 6); a module with a step missing `Set-` or with `Idempotent = $false` is refused with the reason; a retired version stays in old packages |
| WP13 | Wizard step 9: pick enabled steps, order them within their phase, set the mode and the parameters from the typed manifest; step 10 shows them; the generator copies each pinned step version into `Steps/`; the orchestrator resolves `DependsOn`, `Order`, `Scope = 'FirstNode'`, and `RequiresReboot`. Slice 1 (step 9 in layout A, the checks of P39 and P40 with the dependency cycle, the pinned versions with hash, mode, and values in migration `0012`, and the step 10 table of P41, shown as a full-width card 9 after card 8) is built 2026-12-23 and accepted on LAB the same day; slice 2 (the generator copies each pinned step from the cache with a hash check and writes `CustomSteps` into `Definition.psd1`; the orchestrator passes the values in `$Context.Parameters`, runs `Verify` and `Handoff` as test only, runs `FirstNode` and `Cluster` steps once on the first node, which runs before the others, and refuses a missing or later `DependsOn`) is built 2026-12-23 and accepted on LAB the same day: `WP8-Gmsa` version 6 with `AvExclusion` 1.0.0 (Execute, `ExtraPaths` `C:\Temp`) and `MarkerFile` 1.0.1 generated the same package twice (`WP8-Gmsa-v6-0C120F621CEE`); on SQLLabSQL2 run 1 changed only MarkerFile (AvExclusion had run in version 5) and run 2 changed nothing; the first LAB run found that `MarkerFile` 1.0.0 used `-Encoding utf8NoBOM` in a script block that runs in Windows PowerShell 5.1 on the node, fixed as the sample version 1.0.1 | L | A definition with the lab step generates the same content hash twice; the package runs the step on LAB, and a second run changes nothing; a dependency cycle is refused in step 9 |
| WP14 | Execution modes per owner team and environment (S4, S5), set on the profiles page; built-in steps `GmsaAccount` (create the gMSA and its retrieval principals) and the SPN step with `ExecutionModes` `Execute`, `Verify`, `Handoff` and a `RequestTemplate`; `prerequisites/requests.md` and one script per owner team in the package; the prerequisites stage and `-CheckOnly` (P21); an *access denied* in `Execute` names `Handoff` as the remedy. Designed 2026-12-25 with mockups (P42 to P46). Slice 1: the owner teams card and migration `0013` (table `OwnerTeam`, `Profile.ExecutionModes`), the execution modes card of the profile editor, the modes in a version's profile copy, and step 9 showing a mode a profile sets read-only. Slice 2: `GmsaAccount`, `Spn` 2.0.0 in PreInstall, the setting **gMSA OU**, the requests and scripts in the package, the step 4 notice, the step 10 card **Requests for owner teams**, the prerequisites stage, `-CheckOnly`, and the *access denied* remedy. **Slice 1 built 2026-12-25** (2215 tests pass). **Slice 2 built 2026-12-25** (2288 tests pass); **spec criterion 9 passed on LAB 2026-12-25** with `WP14-handoff-v1-82A2C4537EFD` (gMSA `sqlwp14$`, instance WP14 on SQLLabSQL2: -CheckOnly 2, run 2 with nothing installed, `Request-AD.ps1` as the AD team, -CheckOnly 0, install, rerun without change); **WP14 accepted by the owner 2026-12-25** after the UI review (2289 tests); merged to `main`; the merge of WP10 to WP13 into `main` moved the work to the branch `phase-2-WP14` | L | With the Prod profile set to `Handoff` for `AD`, the package for a new gMSA contains the AD team's request and script; the run stops before any change while the gMSA is missing and passes after the AD team ran the script (spec criterion 9) |
| WP15 | Prerequisite requests: created when a package is generated (P47) and carried to newer versions (P48), states `Created`, `Sent`, `Checking`, `Verified`, `CheckFailed`, `Attested`, `Cancelled` with a `RequestEvent` timeline; a new definition version cancels requests no longer needed; owner teams and their roles (P22); status on the start page and in step 10; owner team page with download, **Mark done**, and the timeline | L | An AD team member sees only the AD requests of their customer; **Mark done** on a manual channel sets `Attested`; a changed definition version cancels the old request and creates the new one. Slice 1 (owner team roles, migration `0014`) and slice 2 (requests at Generate, Customer > Requests) built 2026-12-25; slice 3 (request status in step 10, start page card, Start for owner team members) built 2026-12-25. **WP15 accepted by the owner on LAB 2026-12-25** (an AD team member sees only the Lab AD requests, Mark done sets Attested, a changed port cancels the SPN request and creates the new one); merged to `main` |
| WP16 | Verification channels, chosen per site on the profiles page: the direct channel as a PSU schedule every 15 minutes plus **Re-run verification** (P23), and the manual upload with signed results (P24, V1 to V5); the run host side reads the key from its vault and writes the signed file with `-CheckOnly`; the profile page creates, shows once, rotates, and revokes keys and shows each key's creation date, expiry date, and days left, with a warning from 14 days before the expiry | M | Spec criterion 10 without the ticket part: a request turns `Verified` within 15 minutes after the AD team creates the gMSA; criterion 16: an upload with a wrong signature, unknown package hash, reused nonce, or a result older than 24 hours is refused, a valid one sets `Verified`; after a rotation the old key is accepted for 7 days and then refused, a result signed with an expired key is refused, and the profile page and the start page show the warning 14 days before the expiry |
| | WP16 slices (owner, 2026-12-25): **1** channel setting per profile, signing keys (create shown once, rotate, revoke, expiry warning on the profile page and the start page), migration 0015; **2** `-CheckOnly` signs the result with `SqlWizardResultKey`, **Upload result** on Customer > Requests with the V3 checks and the status changes of P54; **3** direct channel: PSU schedule every 15 minutes, **Test AD query**, **Re-run verification** in step 10; LAB: RSAT AD PowerShell on SQLLabPSU1 (approved). Slice 1 built 2026-12-25; the vault default moved to `Database` (LAB has no `BuiltInLocalVault`) with a read-back over `$Secret:`, `Get-PSUVariable` and `Get-Secret`; **slice 1 accepted on LAB 2026-12-27** (+ Key, Rotate, Revoke, disabled buttons without Manual, profile delete refused while keys are not revoked). **Slice 2 built 2026-12-27**: `-CheckOnly` signs `body` with HMAC-SHA256 (key stored on the run host as `<key ID>:<key>`), the package carries `prerequisites/requests.json`, **Upload result** on Customer > Requests with seven checks (file, package seen by the uploader, signature of the channel profile, key accepted, nonce, 24 hours, requests of the definition), migration 0016 (`CheckResult`); **slice 2 accepted on LAB 2026-12-27** (signed -CheckOnly on the run host, upload accepted, same file refused by the nonce, changed file refused by the signature); run host set-up in the administration guide. **Slice 3 built 2026-12-27**: the gMSA and SPN requests store what to check (migration 0017, `CheckData`, and the table `VerificationRun`), the PSU schedule `SQL Install Wizard direct verification` (`Invoke-SqlWizardScheduledVerification`, every 15 minutes) checks the open and attested ones of definitions with `Direct` read-only as the PSU service account and sets `Verified` or `CheckFailed`, an AD error leaves the status; **Test AD query** on the card Verification, the channel line and **Re-run verification** in step 10 (Manual shows the `-CheckOnly` command); a profile with `Direct` owns keys too, and the upload accepts its results for custom steps. Owner LAB review 2026-12-27: the AD module failed in PSU (missing `System.ServiceModel.NetTcp`), so the checks moved to LDAP; with `Direct` the keys are folded under **Keys for custom step results** (open when keys exist, owner's choice); the Test AD query dialog lists each check with a mark; an open outcome sets `Checking` while nobody reported the work done and `CheckFailed` only after `Attested`, `Verified`, or `CheckFailed`, for the direct check and the upload (owner, 2026-12-27); option 1 (engine account on the existing gMSA `sqlsvc2$`) verified both requests on LAB. **Slice 3 accepted on LAB 2026-12-27; WP16 accepted by the owner** (criterion 10: a request turns `Verified` by the direct check without anyone touching the app; criterion 16: refusals of signature, package hash, nonce, and age, rotation with the 7-day overlap, and the refusal of an expired key) | | |
| WP17 | Node inventory (P25): every run writes a signed inventory result; upload and an inventory view per customer with the SSMS version, older-than-required flag, tool versions, and SQL Server build. Customer software (P26, P31): who manages the software per customer; **Customer > Software** with the required SSMS version, the layout share, and the customer's own tool archives; the same values per customer under **Administration > Software** for customers the MSP manages | M | An inventory uploaded from a LAB run shows SQL2's SSMS 22.13.2 as current; after raising the customer's required version, the same inventory shows it as older |
| | WP17 slices (owner, 2026-12-28): **1** every run writes a signed inventory, migration 0018, one upload dialog for both result files, **Customer > Inventory** (table, Needs attention), start page warning; **2** customer software: **Software managed by** on Administration > Customers, own SSMS version and own tool archives per customer, **Customer > Software**, **Software per customer** on Administration > Software, Generate, step 8, the layout script, and the inventory use the customer's values (migration 0019), and the stale flag (P58). **Slice 1 built and accepted on LAB 2026-12-28.** **Slice 2 built and accepted on LAB 2026-12-28; WP17 accepted (owner, 2026-12-28)**: only a customer with an Admin role can manage its software; an Administrator edits every customer's values (owner, LAB check 2026-12-28); own archives live in `customers\<customer id>` below the tool archive folder | | |
| WP18 | Email when every request of a definition is `Verified` or `Attested`, listing the `Attested` ones (P27); email listing the nodes that need attention per customer (P58) | S | The LAB test SMTP server receives exactly one mail per definition version; without SMTP settings the start page shows the notice |
| WP19 | Phase 2 acceptance on LAB | M | [Phase 2 acceptance](#phase-2-acceptance) passes |

Sizes are relative: S is up to a few days, M about a week, L about two
weeks for one engineer.

## Data schema for phase 2

All changes are new migrations after `0004`, each forward-only like the
phase 1 migrations; existing rows keep working without a manual step.

| Table | Change |
| --- | --- |
| `EnvironmentProfile` | Add `UpdatedAt` and `UpdatedBy` (WP10, migration `0005`); unused after migration `0007` (P33), which moves its rows to `Profile` |
| `SiteProfile` | Add `UpdatedAt` and `UpdatedBy` (WP10, migration `0005`); unused after migration `0007` (P33), which moves its rows to `Profile` |
| `ProfileLayer` | New (WP10, migration `0007`): `Id`, `CustomerId`, `Name`, `Position` |
| `Profile` | New (WP10, migration `0007`): `Id`, `LayerId`, `Name`, `Settings` (JSON), `UpdatedAt`, `UpdatedBy`; `Policies` (JSON, WP11, migration `0009`, P34); `ExecutionModes` (JSON object of team and mode, WP14, migration `0013`, P43), which a saved version's `Layers` copy keeps; later `VerificationChannel` (WP16) |
| `DefinitionProfile` | New (WP10, migration `0007`): `DefinitionId`, `LayerId`, `ProfileId`, at most one profile per layer; replaces `InstallDefinition.SiteProfileId`, which stays unused. Since migration `0008` it holds the profiles of the latest saved version |
| `DefinitionVersion` | Add `Layers` (WP10, migration `0008`): JSON copy of the baseline and the chosen profiles with their settings at save time; versions saved before get the values of that moment |
| `BaselineProfile` | Add `Policies` (JSON, WP11, migration `0009`, P34): the baseline's rules, which apply to every customer. P34 replaced the planned `Policy` table |
| `StepSource` | New (WP12, migration `0010`): `Id`, `Name`, `Kind` (`Repository`, `Folder`, `BuiltIn`), `Location`, `CreatedAt`, `CreatedBy` |
| `StepModuleVersion` | New (WP12, migration `0010`): `ModuleName`, `Version`, `SourceId`, `Hash`, `Status` (`Imported`, `Deprecated`, `Retired`), `ImportedAt`, `ImportedBy`; replaces the phase 1 table `Step`, which nothing wrote. The cache path follows from module and version |
| `StepVersion` | Rebuilt (WP12, migration `0010`; phase 1 never wrote it): `ModuleVersionId`, `Name`, `Version`, `Phase`, `OrderNumber`, `Scope`, `OwnerTeam`, `Manifest` (JSON), `Hash`; immutable |
| `CustomerStep` | New (WP12, migration `0010`): `CustomerId`, `StepVersionId`, `State` (`Enabled`, `Deprecated`, `Retired`); no row means off (P36) |
| `StepSelection` | Rebuilt empty in migration `0010` with `DefinitionVersionId`, `StepVersionId`, `Hash`; WP13 (migration `0012`) adds `Mode` and `Parameters` (JSON) and makes the rows immutable. The order is not stored: it comes from the manifest (P39) |
| `OwnerTeam` | New (WP14, migration `0013`, P42): `Id`, `CustomerId`, `Name`, `CreatedAt`, `CreatedBy`; `SQL` is implicit and not stored. WP15 (migration `0014`, P49) adds the permission `OwnerTeam` and the column `OwnerTeamId` to `CustomerRole` |
| `RoleMember` | New: `RoleName`, `Kind` (`WindowsGroup`, `Claim`, `User`), `ClaimType`, `Value`; filled from `CustomerRole.IdentityGroup` by the migration |
| `PrerequisiteRequest` | New (WP15, migration `0014`, P47): `Id`, `DefinitionId`, `DefinitionVersionId`, `PackageId`, `StepName`, `OwnerTeamId` (NULL once the team is removed), `TeamName`, `Status`, `RequestKey` (team, step, and canonical objects), `Title`, `Objects` (JSON), `Markdown`, `Script`, `CreatedAt`, `UpdatedAt`, `LastCheckedAt` |
| `RequestEvent` | New (WP15): `Id`, `RequestId`, `At`, `Source` (the user, or `Generator`), `Status` (the status it set, or empty), `Message` |
| `SigningKey` | New: `Id`, `ProfileId`, `Channel`, `SecretName` (the key itself stays in the PSU vault), `CreatedAt`, `CreatedBy`, `ExpiresAt`, `ReplacedAt`, `RevokedAt` |
| `CheckResult` | New: `Id`, `RequestId`, `Channel`, `Outcome`, `PackageHash`, `Nonce` (unique), `Collector`, `CollectedAt`, `Observed` (JSON) |
| `NodeInventory` | New: `CustomerId`, `ComputerName`, `PackageHash`, `CollectedAt`, `Data` (JSON) |
| `SoftwareRequirement` | Add an optional `CustomerId`; a row without one is the global version |
| `Customer` | Add `SoftwareManagedBy` (`MSP` or `Customer`, WP17) |
| `CustomerRole` | Allow the permission `Admin` (WP10, migration `0006`) and `StepMaintainer` (WP12, migration `0011`) |

Every new table that holds customer data carries `CustomerId` directly or
through its definition version, and every query filters by it (spec
criterion 17).

## Package changes

```text
Install-SqlServer.ps1          # new: -CheckOnly, exit code 2 for open requests
prerequisites/
  requests.md                  # one section per request, per owner team
  AD/
    New-SqlWizardGmsa.ps1      # reviewed and run by the AD team itself
    Register-SqlWizardSpn.ps1
Steps/
  <BuiltIn>/                   # as in phase 1
  <Module>/<Step>/             # pinned custom step versions, by hash
results/                       # written by the run host, never generated
```

- Scripts for owner teams contain object names and values only, never a
  credential (S2, V4); the secret scan covers them.
- The manifest records each custom step's module, version, and hash, so
  the content hash changes when a step version changes (G2).
- The signing key is never in the package (P24); the run host reads it from
  its SecretManagement vault, and a run without the key still works but
  writes unsigned results that PSU refuses.

## Test strategy

The phase 1 [test strategy](phase-1-standalone-mvp-plan.md#test-strategy)
holds. Phase 2 adds:

- Table-driven unit tests for the policy engine: every type, every layer,
  and the layer named in the violation.
- Step library tests with fixture modules: valid, missing `Set-`,
  `Idempotent = $false`, a parse error, a planted secret, and a dependency
  cycle. A QA test proves that no app code path dot-sources or imports a
  file from the step cache (P18).
- Signature tests: a valid result, each V3 rejection, and a replayed nonce.
- Customer isolation tests extended to owner teams, requests, results,
  inventory, and step enablement.
- LAB runs for WP13, WP14, WP16, and WP17, logged under `lab/results/`.

## Phase 2 acceptance

Phase 2 is accepted when the specification's criteria below pass on LAB:

| Spec criterion | Proof |
| --- | --- |
| 4: a Prod definition that violates a policy cannot be generated, and step 10 names the policy and the layer | WP11 unit tests and a LAB check in the app |
| 6: an imported step module version appears in step 9 without an app redeployment | WP12 import of `SqlInstallSteps.Lab` on LAB (imported and enabled without a restart, 2026-12-23); step 9 follows with WP13 |
| 9: Prod AD steps in `Handoff` produce `prerequisites/requests.md`; the prerequisites stage fails without change while a request is open and passes once it is fulfilled | WP14 run logs on LAB; the run host takes the pipeline's place until phase 4 |
| 10, without tickets: with the direct channel a request turns `Verified` within 15 minutes after the AD object exists, without anyone touching the app | WP16 on LAB; the ticket part follows in phase 5 |
| 16: a wrong signature, unknown package hash, or reused nonce is refused; a valid upload sets `Verified` | WP16 unit tests and an upload on LAB |
| 17, extended: a member of one customer's roles sees no requests, results, owner teams, inventory, or step enablement of another customer | WP15 and WP16 tests with two customers |
| Phase 2 addition: a role member added by name or by group claim gets the role's access without the customer's AD | WP20 on LAB |
| Phase 2 addition: an uploaded inventory shows each node's SSMS version against the customer's required version | WP17 on LAB |
| Phase 1 criteria 1, 2, 3, 7, 11: unchanged | A rerun of the phase 1 LAB packages with the phase 2 build changes nothing |

## Risks

| Risk | Effect | Mitigation |
| --- | --- | --- |
| A step module carries harmful or broken code | A customer's nodes are damaged, or the app is compromised | P18 keeps step code out of the app; import validation refuses what it can detect; the step runs only after review in the package, and the content hash pins it |
| PSResourceGet on the PSU host cannot reach the step feed, or fails on dotted names (see the delivery section of the spec) | Import fails | Folder sources as the fallback; search with the full module name or a wildcard |
| The PSU service account cannot read AD attributes such as `PrincipalsAllowedToRetrieveManagedPassword` | The direct channel never verifies the gMSA request | LAB2 checks it first; fall back to the manual channel for that check |
| A signing key leaks, or a rotation is missed | Forged results set `Verified`, or valid results are refused after the expiry | Keys only in vaults and shown once (P24), 90-day expiry shown on the profile page with a warning from 14 days before, revocation on the profile page, the pipeline prerequisites job in phase 4 stays the final gate, and `Verified` never starts a Prod install by itself (Q25) |
| `New-UDStepper` gets slow with step 9's dynamic forms | Step validation above 2 seconds (N3) | The WP6 timing test runs for step 9 too; parameters forms render once per selected step |
| The orchestrator grows complex with modes, dependencies, and scopes | Reruns change state or resume at the wrong step | Every mode and scope gets a unit test of the run plan; LAB reruns prove no change |

## See also

- [SQL Install Wizard specification](../spec/sql-install-wizard-spec.md)
- [Phase 1 plan](phase-1-standalone-mvp-plan.md)
- [Administration and development guide](../administration-guide.md)
