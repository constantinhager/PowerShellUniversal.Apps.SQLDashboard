# Spike S1 result

Spike S1 of the [phase 1 plan](phase-1-standalone-mvp-plan.md) answers four
questions on the LAB PSU host before WP1, WP6, and WP7 start. This file
records each answer as it is found.

| Field | Value |
| --- | --- |
| Status | In progress: tests 1 and 2 done |
| PSU | 2027.1.1 on `SQLLabPSU1`, Devolutions developer license |
| Branch | `ai/s1-spike` |

## Test 1: SQLite in the PowerShell 7 environment

**Result: passed on 2026-12-12.** The module's bundled `Microsoft.Data.Sqlite`
loads in the PSU environment `PowerShell 7`, writes and reads a row in WAL
mode, and no other SQLite assembly is loaded in that process.

| Item | Observed on LAB |
| --- | --- |
| Process | `C:\Program Files (x86)\Universal\Hosts\7.5\PowerShellUniversal.Host.exe` |
| PowerShell | 7.6.10 |
| Runtime | .NET 10.0.16 |
| SQLite | 3.49.1, from the bundled `e_sqlite3.dll` |
| Journal mode | `wal` |
| Loaded SQLite assemblies | Only the four from the module's `lib` folder: `Microsoft.Data.Sqlite` 10.0.10.0, SQLitePCLRaw `core`, `provider.e_sqlite3`, and `batteries_v2` 2.1.11.2622 |
| Database | `C:\ProgramData\SqlInstallWizard\spike-s1.db`, created by the PSU service account |

Findings:

- PSU runs the `PowerShell 7` environment in its own host process, which
  bundles the PowerShell SDK. It does not start the installed `pwsh.exe`. The
  module therefore runs on the .NET version of the PSU release, here
  .NET 10, not on the .NET version of the installed PowerShell 7.
- The managed assemblies are the same versions as, and byte-identical to,
  the copies PSU 2027.1.1 ships (plan P5). The bundled native library is
  older than PSU's: SQLite 3.49.1 against a build with a 2026-06-26 source
  date.
- Pooled connections keep the database file locked after `Dispose`; a
  Pester `TestDrive` cleanup failed until pooling was turned off. WP1
  requires `Pooling = false`.
- Decision for the app: the module ships its own environment
  `SqlInstallWizard` of type PowerShell 7 in `.universal/environments.ps1`,
  and the app uses it (spec A7, plan P11). The shared `PowerShell 7`
  environment can host other apps in the same process; a dedicated
  environment keeps the module's assemblies away from them. Checked on the
  developer PSU 2027.1.1: `PowerShell 7` is "the PowerShell 7 version
  included with PowerShell Universal" and runs as a `--dashboard` child
  process of `Universal.Server.exe`. The type `Isolated` (multi-pwsh) would
  select a specific PowerShell release, but downloads it and is documented
  for jobs; it is not used.
- PSU host processes keep the module's DLLs loaded and locked. Replacing or
  removing a module folder needs PSU stopped first; the LAB copy script does
  that. WP7 must cover it for uninstall and for removing old versions.
- To confirm on LAB with the next module copy: the app runs in its own
  `PowerShellUniversal.Host.exe` process for `SqlInstallWizard`.

## Test 2: Wizard stepper

**Result: passed (2026-12-12).** The stepper meets the specification's
draft, validation, and jump-back rules, with one limit described below.
Tested on `/spike-s1-stepper` with three steps: Topology, Cluster (not for
standalone), and Instance.

| # | Check | Observed on LAB |
| --- | --- | --- |
| 1 | Validation on **Next** blocks an invalid instance name | Passed. The stepper stays on the step, marks its label red, and shows the `-ValidationError` text below the field |
| 2 | Standalone skips Cluster with `New-UDValidationResult -ActiveStep 2` | Passed. **Back** from Instance returns to Topology, not to the skipped Cluster step |
| 3 | Jump back to a completed step by its label (`-NonLinear`) | Passed. The entered values are kept |
| 4 | A label click skips the validation of the step it leaves | Confirmed limit: with `-NonLinear` the engineer can click a later label and skip `-OnValidateStep` |
| 5 | Draft saved after every step and restored after a page reload | Passed on the second run: after a reload the stepper opens at the saved step, and a jump back shows the saved values |
| 6 | **Finish** shows the submitted state and removes the draft | Passed |

Server-side validation took 0.058 ms. Rule N3 is about the full round trip,
which the WP6 timing test measures.

Consequences for WP6:

- `-NonLinear` gives the required jump back, but a label click bypasses
  `-OnValidateStep`. The wizard therefore validates the whole definition
  again on **Finish** and before every save, not only per step.
- Topology-dependent steps stay in the stepper and are skipped with
  `-ActiveStep`; **Back** already skips them correctly.
- `$Body` in `-OnFinish` is JSON that holds every field twice, at the top
  level and under `context`, plus a `$type` property with the .NET type
  name. The wizard reads `context` only and ignores `$type`.
- Text outside the stepper, such as the draft line, is rendered once at page
  load and does not refresh by itself; WP6 uses `New-UDDynamic` for it.

## Test 3: Role creation from the app

Pending. The spike page `/spike-s1-roles` creates the role
`SpikeS1-TestRole`, mapped to the builtin Users group SID, finds it with
`Get-PSURole`, and removes it again, in two connection modes:

- **Integrated:** `-Integrated`, which runs the command inside PSU without
  a token. The help says it works only from within PowerShell Universal.
- **App token:** `-ComputerName http://localhost:5000 -AppToken` with the
  secret variable `SqlWizardAppToken`. The module's environment
  `SqlInstallWizard` makes only that variable available.

## Test 4: `.universal/` survives packaging

Pending.
