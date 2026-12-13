# Changelog for PowerShellUniversal.Apps.SQLDashboard

The format is based on and uses the types of changes according to [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Sampler module scaffold with build, test, GitVersion, and Azure Pipelines
  configuration.
- `New-UDSQLDashboardApp` returns the app with a start page.
- PowerShell Universal registration in `.universal/`: the app requires
  authentication and the `SqlWizard-User` or `Administrator` role, and the
  module ships the `SqlWizard-User` base role.
- QA tests that check the app files in the built module.
- AutomatedLab scripts in `lab/` that deploy and remove the test lab and copy
  the built module to its PowerShell Universal host.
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
