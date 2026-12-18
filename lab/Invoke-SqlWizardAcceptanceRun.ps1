<#
    .SYNOPSIS
        Runs a package that the app generated on the lab's run host twice and reports the phase 1 acceptance checks (WP8).

    .DESCRIPTION
        Runs on the Hyper-V host. Takes a package zip that was downloaded
        from the app (-PackagePath) or that the app stored on the PSU host
        (-PackageFileName, the same file the download serves), copies it to
        SQLLabRUN1, extracts it to C:\Packages\<name>, and runs
        Install-SqlServer.ps1 there in PowerShell 7 as the lab admin, -Runs
        times (default 2). The first run installs; every later run must
        succeed with no changed step (criterion 3). Before run 1 it removes
        the package's checkpoints from an earlier run on the run host, so
        run 1 tests every step.

        Afterwards it reads the SQL Server and SQL Server Agent service
        accounts of every node of the package, copies the run folder (logs,
        checkpoints, test results) to the result folder, and writes a
        Markdown report there. The script fails when a check fails.

        Prepare the lab first with .\lab\Initialize-SqlWizardAcceptance.ps1.
        Run elevated in PowerShell 7.4 or later on the Hyper-V host, with
        AutomatedLab installed. A run takes about 15 minutes per new
        instance.

    .PARAMETER PackagePath
        Path of the downloaded package zip on this host.

    .PARAMETER PackageFileName
        File name of a package in C:\ProgramData\SqlInstallWizard\packages on
        the PSU host, for example WP8-Gmsa-v1-0123456789ab.zip.

    .PARAMETER Runs
        Number of runs; every run after the first is a rerun check.

    .PARAMETER ResultRoot
        Folder for the result. Defaults to lab\results\wp8 in the repository,
        which git ignores; not output\, which the build empties. The script
        writes to <ResultRoot>\<package name>.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .EXAMPLE
        .\lab\Invoke-SqlWizardAcceptanceRun.ps1 -PackagePath "$HOME\Downloads\WP8-Gmsa-v1-0123456789ab.zip"

        Installs the downloaded package, runs it a second time, and writes lab\results\wp8\WP8-Gmsa-v1-0123456789ab\result.md.
#>
#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseUsingScopeModifierInNewRunspaces', '', Justification = 'The remote script blocks declare their values with param() and get them through -ArgumentList.')]
[CmdletBinding(DefaultParameterSetName = 'Local')]
param (
    [Parameter(Mandatory, ParameterSetName = 'Local')]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string]
    $PackagePath,

    [Parameter(Mandatory, ParameterSetName = 'PsuHost')]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9-]{0,62}-v\d+-[0-9a-f]{12}\.zip$')]
    [string]
    $PackageFileName,

    [Parameter()]
    [ValidateRange(1, 5)]
    [int]
    $Runs = 2,

    [Parameter()]
    [string]
    $ResultRoot,

    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
if (-not $ResultRoot) {
    $ResultRoot = Join-Path -Path $repositoryRoot -ChildPath 'lab\results\wp8'
}
$progress = { param ([string]$Message) Write-Information -MessageData "$(Get-Date -Format 'HH:mm:ss') $Message" -InformationAction Continue }

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there."
}
Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue
$psuHost = 'SQLLabPSU1'
$runHost = 'SQLLabRUN1'

$packageName = if ($PackagePath) { [System.IO.Path]::GetFileNameWithoutExtension($PackagePath) } else { [System.IO.Path]::GetFileNameWithoutExtension($PackageFileName) }
if ($packageName -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,62}-v\d+-[0-9a-f]{12}$') {
    throw "$packageName is not a package name the app generates (<definition>-v<version>-<hash>)."
}
$resultFolder = Join-Path -Path $ResultRoot -ChildPath $packageName
$null = New-Item -Path $resultFolder -ItemType Directory -Force

if ($PackageFileName) {
    & $progress "Copying $PackageFileName from $psuHost."
    $psuSession = New-LabPSSession -ComputerName $psuHost
    Copy-Item -FromSession $psuSession -Path "C:\ProgramData\SqlInstallWizard\packages\$PackageFileName" -Destination $resultFolder -Force
    $PackagePath = Join-Path -Path $resultFolder -ChildPath $PackageFileName
}

# One remote session per machine with Invoke-Command and Copy-Item -ToSession: Invoke-LabCommand and Copy-LabFileItem
# hung now and then on the Hyper-V host before they reached the machine (2026-12-17).
& $progress "Copying $packageName to $runHost and extracting it."
$runSession = New-LabPSSession -ComputerName $runHost
Invoke-Command -Session $runSession -ArgumentList $packageName -ScriptBlock {
    param ($PackageName)
    $null = New-Item -Path 'C:\Packages' -ItemType Directory -Force
    Remove-Item -LiteralPath (Join-Path -Path 'C:\Packages' -ChildPath "$PackageName.zip") -Force -ErrorAction SilentlyContinue
}
Copy-Item -ToSession $runSession -Path $PackagePath -Destination 'C:\Packages\' -Force
$nodes = Invoke-Command -Session $runSession -ArgumentList $packageName, (Split-Path -Path $PackagePath -Leaf) -ScriptBlock {
    param ($PackageName, $ZipName)
    $target = Join-Path -Path 'C:\Packages' -ChildPath $PackageName
    if (Test-Path -LiteralPath $target) {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
    Expand-Archive -LiteralPath (Join-Path -Path 'C:\Packages' -ChildPath $ZipName) -DestinationPath $target
    Get-ChildItem -LiteralPath (Join-Path -Path $target -ChildPath 'Nodes') -Filter '*.psd1' | ForEach-Object -Process { $_.BaseName }
}

# Run 1 must be a fresh install: a checkpoint left by an earlier failed run of the same package would make the
# orchestrator skip its completed steps as resumed, even after the node was restored to a checkpoint.
$runName = $packageName -replace '-[0-9a-f]{12}$'
Invoke-Command -Session $runSession -ArgumentList $runName -ScriptBlock {
    param ($RunName)
    $stateFolder = Join-Path -Path $env:ProgramData -ChildPath "SqlInstallWizard\runs\$RunName\state"
    if (Test-Path -LiteralPath $stateFolder) {
        Remove-Item -LiteralPath $stateFolder -Recurse -Force
    }
}

# Runs on the run host in PowerShell 7. A script file, not -Command with a script block: that form hung in the
# lab's Windows PowerShell session. exit in Install-SqlServer.ps1 ends only that script and sets $LASTEXITCODE.
$wrapper = @'
param ([string] $PackageFolder, [string] $ResultFile)
$ErrorActionPreference = 'Continue'
$output = & (Join-Path -Path $PackageFolder -ChildPath 'Install-SqlServer.ps1')
$exitCode = $LASTEXITCODE
$run = @($output | Where-Object -FilterScript { $_.PSObject.TypeNames -contains 'SqlInstall.RunResult' }) | Select-Object -Last 1
[pscustomobject]@{
    ExitCode    = $exitCode
    Status      = if ($run) { $run.Status } else { 'NoResult' }
    Changed     = if ($run) { $run.Changed } else { $null }
    RunRoot     = if ($run) { $run.RunRoot } else { $null }
    Error       = if ($run) { [string]$run.Error } else { $null }
    LogFindings = if ($run) { @($run.LogFindings).Count } else { $null }
    Nodes       = @(foreach ($node in @($run.Nodes)) {
            [pscustomobject]@{
                ComputerName = $node.ComputerName
                Status       = $node.Status
                Changed      = $node.Changed
                Error        = [string]$node.Error
                Steps        = @(foreach ($step in @($node.Steps)) { '{0}/{1}: {2}{3}{4}' -f $step.Phase, $step.Step, $step.Status, $(if ($step.Message) { " - $($step.Message)" }), $(if ($step.Report) { " ($($step.Report))" }) })
            }
        })
    Validation  = @(foreach ($validation in @($run.Validation)) { [pscustomobject]@{ ComputerName = $validation.ComputerName; Passed = $validation.Passed; Failed = $validation.Failed } })
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ResultFile -Encoding utf8
'@

$runResults = for ($run = 1; $run -le $Runs; $run++) {
    & $progress "Run $run of $Runs of $packageName on $runHost."
    $started = Get-Date
    $json = Invoke-Command -Session $runSession -ArgumentList $wrapper, $packageName, $run -ScriptBlock {
        param ($Wrapper, $PackageName, $Run)
        $work = Join-Path -Path 'C:\Packages' -ChildPath "$PackageName-wp8"
        $null = New-Item -Path $work -ItemType Directory -Force
        $wrapperPath = Join-Path -Path $work -ChildPath 'Invoke-Run.ps1'
        $resultFile = Join-Path -Path $work -ChildPath "run$Run.json"
        $outFile = Join-Path -Path $work -ChildPath "run$Run.out.txt"
        $errFile = Join-Path -Path $work -ChildPath "run$Run.err.txt"
        Set-Content -LiteralPath $wrapperPath -Value $Wrapper -Encoding UTF8
        Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue
        $arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -PackageFolder "{1}" -ResultFile "{2}"' -f $wrapperPath, (Join-Path -Path 'C:\Packages' -ChildPath $PackageName), $resultFile
        $process = Start-Process -FilePath 'C:\Program Files\PowerShell\7\pwsh.exe' -ArgumentList $arguments -Wait -PassThru -NoNewWindow -RedirectStandardOutput $outFile -RedirectStandardError $errFile
        if (Test-Path -LiteralPath $resultFile) {
            Get-Content -LiteralPath $resultFile -Raw
        }
        else {
            [pscustomobject]@{ ExitCode = $process.ExitCode; Status = 'NoResult'; Error = ((Get-Content -LiteralPath $errFile, $outFile -ErrorAction SilentlyContinue) -join "`n") } | ConvertTo-Json
        }
    }
    $result = $json | ConvertFrom-Json
    $result | Add-Member -NotePropertyName Run -NotePropertyValue $run
    $result | Add-Member -NotePropertyName Minutes -NotePropertyValue ([math]::Round(((Get-Date) - $started).TotalMinutes, 1))
    & $progress "Run ${run}: $($result.Status), $($result.Changed) step(s) changed, exit code $($result.ExitCode)."
    $result
}

& $progress 'Reading the service accounts of the nodes.'
$services = foreach ($node in $nodes) {
    Invoke-Command -Session (New-LabPSSession -ComputerName $node) -ScriptBlock {
        Get-CimInstance -ClassName Win32_Service -Filter "Name = 'MSSQLSERVER' OR Name LIKE 'MSSQL$%' OR Name = 'SQLSERVERAGENT' OR Name LIKE 'SQLAgent$%'" |
            ForEach-Object -Process { [pscustomobject]@{ ComputerName = $env:COMPUTERNAME; Service = $_.Name; Account = $_.StartName; State = $_.State } }
    }
}

$runRoot = @($runResults | Where-Object -FilterScript { $_.RunRoot }) | Select-Object -Last 1 -ExpandProperty RunRoot
if ($runRoot) {
    & $progress "Copying $runRoot from $runHost."
    $logTarget = Join-Path -Path $resultFolder -ChildPath 'run'
    if (Test-Path -LiteralPath $logTarget) {
        Remove-Item -LiteralPath $logTarget -Recurse -Force
    }
    Copy-Item -FromSession $runSession -Path $runRoot -Destination $logTarget -Recurse -Force
    Copy-Item -FromSession $runSession -Path "C:\Packages\$packageName-wp8\*" -Destination $logTarget -Force
}

$firstRun = $runResults | Where-Object -FilterScript { $_.Run -eq 1 }
$checks = @(
    [pscustomobject]@{ Check = 'Run 1 succeeds with exit code 0'; Passed = $firstRun.ExitCode -eq 0 -and $firstRun.Status -eq 'Succeeded'; Detail = "$($firstRun.Status), exit code $($firstRun.ExitCode), $($firstRun.Changed) step(s) changed, $($firstRun.Minutes) min" }
    foreach ($rerun in @($runResults | Where-Object -FilterScript { $_.Run -gt 1 })) {
        [pscustomobject]@{ Check = "Run $($rerun.Run) succeeds and changes nothing (criterion 3)"; Passed = $rerun.ExitCode -eq 0 -and $rerun.Status -eq 'Succeeded' -and $rerun.Changed -eq 0; Detail = "$($rerun.Status), exit code $($rerun.ExitCode), $($rerun.Changed) step(s) changed, $($rerun.Minutes) min" }
    }
    [pscustomobject]@{ Check = 'End-state tests pass in every run'; Passed = -not @($runResults | Where-Object -FilterScript { @($_.Validation).Count -lt @($nodes).Count }).Count -and -not @($runResults | ForEach-Object -Process { @($_.Validation) } | Where-Object -FilterScript { $_.Failed -gt 0 -or $_.Passed -eq 0 }).Count; Detail = (@($runResults | ForEach-Object -Process { $r = $_.Run; @($_.Validation) | ForEach-Object -Process { "run ${r} $($_.ComputerName): $($_.Passed) passed, $($_.Failed) failed" } }) -join '; ') }
    [pscustomobject]@{ Check = 'No secret in the logs'; Passed = -not @($runResults | Where-Object -FilterScript { $_.LogFindings -ne 0 }).Count; Detail = (@($runResults | ForEach-Object -Process { "run $($_.Run): $($_.LogFindings) finding(s)" }) -join '; ') }
)

$lines = @(
    "# Acceptance run of $packageName (WP8)"
    ''
    "Run $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $runHost, $Runs run(s), nodes $($nodes -join ', ')."
    ''
    '| Check | Passed | Detail |'
    '| --- | --- | --- |'
)
foreach ($check in $checks) {
    $lines += "| $($check.Check) | $(if ($check.Passed) { 'Yes' } else { 'No' }) | $($check.Detail) |"
}
$lines += ''
$lines += '## Service accounts'
$lines += ''
$lines += '| Node | Service | Account | State |'
$lines += '| --- | --- | --- | --- |'
foreach ($service in $services) {
    $lines += "| $($service.ComputerName) | $($service.Service) | $($service.Account) | $($service.State) |"
}
foreach ($result in $runResults) {
    $lines += ''
    $lines += "## Run $($result.Run)"
    $lines += ''
    if ($result.Error) {
        $lines += "Error: $($result.Error)"
        $lines += ''
    }
    foreach ($node in @($result.Nodes)) {
        $lines += "- $($node.ComputerName): $($node.Status), $($node.Changed) changed$(if ($node.Error) { ", $($node.Error)" })"
        foreach ($step in @($node.Steps)) {
            $lines += "  - $step"
        }
    }
}
$lines | Write-Output
Set-Content -LiteralPath (Join-Path -Path $resultFolder -ChildPath 'result.md') -Value $lines -Encoding utf8

$failed = @($checks | Where-Object -FilterScript { -not $_.Passed })
if ($failed) {
    throw "The acceptance run of $packageName failed: $(@($failed.Check) -join '; '). See $resultFolder."
}
