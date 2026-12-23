# MarkerFile

The sample step of the SQL Install Wizard. It writes one line to
`C:\ProgramData\SqlInstallSteps.Sample\marker.txt` on every node and changes
nothing else, so a step maintainer can enable it to try the step library
without risk.

| Field | Value |
| --- | --- |
| Phase | `PostInstall`, order 900, on every node |
| Test | The file exists and holds the line |
| Set | Writes the file |
| Parameter | `Text`: the line to write |
| Modes | `Execute`, `Verify`, `Handoff` |

## Use it as a template

Copy the module folder `SqlInstallSteps.Sample` and rename it, for example
to `SqlInstallSteps.Contoso`. A step module holds:

- `<Module>.psd1`, the module manifest, with `ModuleVersion`.
- `Steps\<Name>\step.psd1`, the manifest of each step: name, version,
  owner, phase, order, scope, topologies, parameters, dependencies,
  `Idempotent = $true`, and the execution modes.
- `Steps\<Name>\<Name>.ps1` with only function definitions, among them
  `Test-SqlStep<Name>` (is the state there?) and `Set-SqlStep<Name>` (make
  it so). The package calls Set only when Test returns `$false`.
  A script block sent to the node with `Invoke-Command` runs in Windows
  PowerShell 5.1 there, so it may use only what 5.1 knows (for example no
  `-Encoding utf8NoBOM`).
- `Steps\<Name>\README.md` for the people who review the step.

Publish the module to the feed the app knows as a step source; an
administrator then imports the version on the step library page.

## Changes

- 1.0.1: writes the file with .NET, because the node runs the script block in
  Windows PowerShell 5.1, whose `Set-Content` knows no `utf8NoBOM`.
