# Spike S1 result

Spike S1 of the [phase 1 plan](phase-1-standalone-mvp-plan.md) answers four
questions on the LAB PSU host before WP1, WP6, and WP7 start. This file
records each answer as it is found.

| Field | Value |
| --- | --- |
| Status | In progress: test 1 done |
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
- Decision for the app: the app's `Environment` stays `PowerShell 7`
  (spec A7, plan P11).

## Test 2: Wizard stepper

Pending. The spike page `/spike-s1-stepper` checks the stepper rules of the
specification's [Wizard experience](../spec/sql-install-wizard-spec.md#wizard-experience):

1. Validation on **Next** blocks an invalid instance name with a message.
1. A draft is saved after every step and restored after a page reload.
1. The engineer jumps back to a completed step by clicking its label
   (`-NonLinear`).
1. A topology-dependent step is skipped for standalone with
   `New-UDValidationResult -ActiveStep`.
1. The server-side validation time is shown for rule N3.

## Test 3: Role creation from the app

Pending.

## Test 4: `.universal/` survives packaging

Pending.
