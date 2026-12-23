# AvExclusion

Excludes the folders of a SQL Server instance from Microsoft Defender
Antivirus scans, as Microsoft recommends for data, log, TempDB, and backup
files.

| Field | Value |
| --- | --- |
| Phase | `PreInstall`, order 60, on every node |
| Applies | When Defender Antivirus runs on the node |
| Test | Every folder is in `(Get-MpPreference).ExclusionPath` |
| Set | Adds the missing folders with `Add-MpPreference`; never removes one |
| Parameter | `ExtraPaths`: more folders, for example a full-text catalog |
| Modes | `Execute`, `Verify`, `Handoff` |

The folders come from the definition: `dataPath`, `logPath`, `tempDbPath`,
and `backupPath`. A second run changes nothing.

This step is the sample of the lab's step module `SqlInstallSteps.Lab`. It
shows the layout every step module follows: a `step.psd1` manifest, a script
with a `Test-SqlStep<Name>` and a `Set-SqlStep<Name>` function, and this
README.
