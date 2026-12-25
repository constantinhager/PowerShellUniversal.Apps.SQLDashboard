<#
    .SYNOPSIS
        Runs the handoff acceptance check (spec criterion 9, WP14) with a package whose AD steps run in Handoff.

    .DESCRIPTION
        Runs on the Hyper-V host against LAB2. Takes a package that the app
        stored on the PSU host, for a definition whose profile sets the team
        AD to Handoff and whose gMSA does not exist yet, and checks the whole
        handoff on SQLLabRUN1:

        1. Install-SqlServer.ps1 -CheckOnly exits with code 2 and writes a
           prerequisites result with status Open.
        2. Install-SqlServer.ps1 exits with code 2, runs no node, and the
           instance's service does not exist on any node.
        3. The AD team runs prerequisites/Request-AD.ps1 from the package on
           SQLLabDC1: first with -WhatIf, then for real. Its AD cmdlets run
           as adteam1 (member of AD-SqlServiceAccounts, which may manage
           gMSAs and their SPNs in OU=SQL gMSAs) through
           $PSDefaultParameterValues, so the script itself is used unchanged.
        4. Install-SqlServer.ps1 -CheckOnly exits with code 0 (Fulfilled).
        5. Install-SqlServer.ps1 installs (exit code 0), and a second run
           changes nothing.

        The run host runs the package as the lab admin; in Handoff the
        package only reads AD, so the result does not depend on that
        identity's AD rights. The adteam1 password comes from the local
        vault as the secret SqlWizardLab-adteam1 and is never printed.
        Writes result.md and the run folder to <ResultRoot>\<package name>.
        Fails when a check fails. Run elevated in PowerShell 7.4 or later on
        the Hyper-V host, with AutomatedLab and
        Microsoft.PowerShell.SecretStore installed, after
        Initialize-SqlWizardLab2.ps1.

    .PARAMETER PackageFileName
        File name of a package in C:\ProgramData\SqlInstallWizard\packages on
        the PSU host, for example WP14-Handoff-v1-0123456789ab.zip.

    .PARAMETER ResultRoot
        Folder for the result. Defaults to lab\results\wp14, which git
        ignores.

    .PARAMETER Vault
        SecretManagement vault that keeps the passwords of the lab accounts.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .EXAMPLE
        .\lab\Invoke-SqlWizardHandoffRun.ps1 -PackageFileName 'WP14-Handoff-v1-0123456789ab.zip'

        Runs the five checks and writes lab\results\wp14\WP14-Handoff-v1-0123456789ab\result.md.
#>
#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseUsingScopeModifierInNewRunspaces', '', Justification = 'The remote script blocks declare their values with param() and get them through -ArgumentList.')]
[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9-]{0,62}-v\d+-[0-9a-f]{12}\.zip$')]
    [string]
    $PackageFileName,

    [Parameter()]
    [string]
    $ResultRoot,

    [Parameter()]
    [string]
    $Vault = 'SqlWizardLocal',

    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
if (-not $ResultRoot) {
    $ResultRoot = Join-Path -Path $repositoryRoot -ChildPath 'lab\results\wp14'
}
$progress = { param ([string]$Message) Write-Information -MessageData "$(Get-Date -Format 'HH:mm:ss') $Message" -InformationAction Continue }

Import-Module -Name AutomatedLab -ErrorAction Stop
Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue
$teamCredential = Get-Secret -Vault $Vault -Name 'SqlWizardLab-adteam1'
if ($teamCredential -isnot [pscredential]) {
    throw "The vault $Vault has no PSCredential SqlWizardLab-adteam1. Run Initialize-SqlWizardLab2.ps1 first."
}

$packageName = [System.IO.Path]::GetFileNameWithoutExtension($PackageFileName)
$resultFolder = Join-Path -Path $ResultRoot -ChildPath $packageName
$null = New-Item -Path $resultFolder -ItemType Directory -Force

& $progress "Copying $PackageFileName from SQLLabPSU1."
Copy-Item -FromSession (New-LabPSSession -ComputerName 'SQLLabPSU1') -Path "C:\ProgramData\SqlInstallWizard\packages\$PackageFileName" -Destination $resultFolder -Force
$packagePath = Join-Path -Path $resultFolder -ChildPath $PackageFileName
$extracted = Join-Path -Path $resultFolder -ChildPath 'package'
if (Test-Path -LiteralPath $extracted) {
    Remove-Item -LiteralPath $extracted -Recurse -Force
}
Expand-Archive -LiteralPath $packagePath -DestinationPath $extracted
$requestScript = Join-Path -Path $extracted -ChildPath 'prerequisites\Request-AD.ps1'
if (-not (Test-Path -LiteralPath $requestScript -PathType Leaf)) {
    throw "$PackageFileName has no prerequisites\Request-AD.ps1: choose a profile that sets the team AD to Handoff and generate the package again."
}
$definition = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $extracted -ChildPath 'Definition.psd1')
$nodes = @(Get-ChildItem -LiteralPath (Join-Path -Path $extracted -ChildPath 'Nodes') -Filter '*.psd1' | ForEach-Object -Process { $_.BaseName })
$instanceNames = @(foreach ($node in $nodes) { (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $extracted -ChildPath "Nodes\$node.psd1")).Settings.instanceName })

& $progress "Copying $packageName to SQLLabRUN1 and extracting it."
$runSession = New-LabPSSession -ComputerName 'SQLLabRUN1'
$runName = $packageName -replace '-[0-9a-f]{12}$'
Invoke-Command -Session $runSession -ArgumentList $packageName, $runName -ScriptBlock {
    param ($PackageName, $RunName)
    $null = New-Item -Path 'C:\Packages' -ItemType Directory -Force
    Remove-Item -LiteralPath "C:\Packages\$PackageName.zip" -Force -ErrorAction SilentlyContinue
    $stateFolder = Join-Path -Path $env:ProgramData -ChildPath "SqlInstallWizard\runs\$RunName\state"
    if (Test-Path -LiteralPath $stateFolder) {
        Remove-Item -LiteralPath $stateFolder -Recurse -Force
    }
}
Copy-Item -ToSession $runSession -Path $packagePath -Destination 'C:\Packages\' -Force
Invoke-Command -Session $runSession -ArgumentList $packageName -ScriptBlock {
    param ($PackageName)
    $target = "C:\Packages\$PackageName"
    if (Test-Path -LiteralPath $target) {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
    Expand-Archive -LiteralPath "C:\Packages\$PackageName.zip" -DestinationPath $target
}

# A script file in PowerShell 7 on the run host: -Command with a script block hung in the lab's Windows PowerShell session.
$wrapper = @'
param ([string] $PackageFolder, [string] $ResultFile, [switch] $CheckOnly)
$ErrorActionPreference = 'Continue'
$output = & (Join-Path -Path $PackageFolder -ChildPath 'Install-SqlServer.ps1') -CheckOnly:$CheckOnly
$exitCode = $LASTEXITCODE
$run = @($output | Where-Object -FilterScript { $_.PSObject.TypeNames -contains 'SqlInstall.RunResult' }) | Select-Object -Last 1
$checkFile = if ($run -and $run.PrerequisiteResultPath -and (Test-Path -LiteralPath $run.PrerequisiteResultPath)) { Get-Content -LiteralPath $run.PrerequisiteResultPath -Raw | ConvertFrom-Json } else { $null }
[pscustomobject]@{
    ExitCode      = $exitCode
    Status        = if ($run) { $run.Status } else { 'NoResult' }
    Changed       = if ($run) { $run.Changed } else { $null }
    RunRoot       = if ($run) { $run.RunRoot } else { $null }
    Error         = if ($run) { [string]$run.Error } else { $null }
    LogFindings   = if ($run) { @($run.LogFindings).Count } else { $null }
    NodeCount     = if ($run) { @($run.Nodes | Where-Object -FilterScript { $_ }).Count } else { $null }
    CheckStatus   = if ($checkFile) { $checkFile.status } else { $null }
    Prerequisites = @(foreach ($item in @($run.Prerequisites)) { '{0} {1} ({2}, {3}): {4}{5}' -f $item.ComputerName, $item.Step, $item.OwnerTeam, $item.Mode, $item.Status, $(if ($item.Message) { " - $($item.Message)" }) })
    Steps         = @(foreach ($node in @($run.Nodes)) { foreach ($step in @($node.Steps)) { '{0} {1}/{2}: {3}{4}' -f $node.ComputerName, $step.Phase, $step.Step, $step.Status, $(if ($step.Message) { " - $($step.Message)" }) } })
    Validation    = @(foreach ($validation in @($run.Validation)) { '{0}: {1} passed, {2} failed' -f $validation.ComputerName, $validation.Passed, $validation.Failed })
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ResultFile -Encoding utf8
'@

$invokeRun = {
    param ([string]$Label, [bool]$CheckOnly)
    & $progress "$Label$(if ($CheckOnly) { ' (-CheckOnly)' })."
    $started = Get-Date
    $json = Invoke-Command -Session $runSession -ArgumentList $wrapper, $packageName, $Label, $CheckOnly -ScriptBlock {
        param ($Wrapper, $PackageName, $Label, $CheckOnly)
        $work = "C:\Packages\$PackageName-wp14"
        $null = New-Item -Path $work -ItemType Directory -Force
        $wrapperPath = Join-Path -Path $work -ChildPath 'Invoke-Run.ps1'
        $name = $Label -replace '[^A-Za-z0-9]', ''
        $resultFile = Join-Path -Path $work -ChildPath "$name.json"
        Set-Content -LiteralPath $wrapperPath -Value $Wrapper -Encoding UTF8
        Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue
        $arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -PackageFolder "{1}" -ResultFile "{2}"{3}' -f $wrapperPath, "C:\Packages\$PackageName", $resultFile, $(if ($CheckOnly) { ' -CheckOnly' })
        $process = Start-Process -FilePath 'C:\Program Files\PowerShell\7\pwsh.exe' -ArgumentList $arguments -Wait -PassThru -NoNewWindow -RedirectStandardOutput (Join-Path -Path $work -ChildPath "$name.out.txt") -RedirectStandardError (Join-Path -Path $work -ChildPath "$name.err.txt")
        if (Test-Path -LiteralPath $resultFile) {
            Get-Content -LiteralPath $resultFile -Raw
        }
        else {
            [pscustomobject]@{ ExitCode = $process.ExitCode; Status = 'NoResult' } | ConvertTo-Json
        }
    }
    $result = $json | ConvertFrom-Json
    $result | Add-Member -NotePropertyName Label -NotePropertyValue $Label
    $result | Add-Member -NotePropertyName Minutes -NotePropertyValue ([math]::Round(((Get-Date) - $started).TotalMinutes, 1))
    & $progress "${Label}: $($result.Status), exit code $($result.ExitCode)."
    $result
}

$instanceServices = {
    @(foreach ($node in $nodes) {
            Invoke-Command -Session (New-LabPSSession -ComputerName $node) -ArgumentList (, [string[]]$instanceNames) -ScriptBlock {
                param ([string[]]$InstanceNames)
                foreach ($instanceName in $InstanceNames) {
                    $serviceName = if ($instanceName -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$instanceName" }
                    Get-CimInstance -ClassName Win32_Service -Filter "Name = '$serviceName'" | ForEach-Object -Process { "$env:COMPUTERNAME $($_.Name) $($_.StartName) $($_.State)" }
                }
            }
        })
}

$results = [System.Collections.Generic.List[object]]::new()
$results.Add((& $invokeRun 'Check 1' $true))
$results.Add((& $invokeRun 'Run 1' $false))
$servicesBefore = & $instanceServices

& $progress 'The AD team runs Request-AD.ps1 on SQLLabDC1 as adteam1: -WhatIf, then for real.'
$teamOutput = Invoke-Command -Session (New-LabPSSession -ComputerName 'SQLLabDC1') -ArgumentList (Get-Content -LiteralPath $requestScript -Raw), $teamCredential -ScriptBlock {
    param ([string]$ScriptText, [pscredential]$TeamCredential)
    $path = Join-Path -Path $env:TEMP -ChildPath 'Request-AD.ps1'
    Set-Content -LiteralPath $path -Value $ScriptText -Encoding UTF8
    # Every AD cmdlet of the unchanged script runs as the AD team member.
    $PSDefaultParameterValues['*-AD*:Credential'] = $TeamCredential
    try {
        $whatIf = & $path -WhatIf *>&1 | ForEach-Object -Process { "WhatIf: $_" }
        $real = & $path -Verbose *>&1 | ForEach-Object -Process { "Run: $_" }
        @($whatIf) + @($real)
    }
    catch {
        "Failed: $($_.Exception.Message)"
    }
    finally {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}
$teamFailed = @($teamOutput | Where-Object -FilterScript { $_ -like 'Failed:*' }).Count -gt 0

$results.Add((& $invokeRun 'Check 2' $true))
$results.Add((& $invokeRun 'Run 2' $false))
$results.Add((& $invokeRun 'Run 3' $false))
$servicesAfter = & $instanceServices

$byLabel = @{}
foreach ($result in $results) {
    $byLabel[$result.Label] = $result
}
$checks = @(
    [pscustomobject]@{ Check = '-CheckOnly exits with 2 and writes status Open'; Passed = $byLabel['Check 1'].ExitCode -eq 2 -and $byLabel['Check 1'].CheckStatus -eq 'Open'; Detail = "exit code $($byLabel['Check 1'].ExitCode), file status $($byLabel['Check 1'].CheckStatus)" }
    [pscustomobject]@{ Check = 'The run stops with 2 before any change'; Passed = $byLabel['Run 1'].ExitCode -eq 2 -and $byLabel['Run 1'].Status -eq 'Waiting' -and $byLabel['Run 1'].NodeCount -eq 0 -and $servicesBefore.Count -eq 0; Detail = "exit code $($byLabel['Run 1'].ExitCode), $($byLabel['Run 1'].Status), $($byLabel['Run 1'].NodeCount) node(s) run, instance services: $(if ($servicesBefore.Count) { $servicesBefore -join '; ' } else { 'none' })" }
    [pscustomobject]@{ Check = 'The AD team runs Request-AD.ps1 with its own rights'; Passed = -not $teamFailed; Detail = "$(@($teamOutput).Count) output line(s)$(if ($teamFailed) { ': ' + (@($teamOutput | Where-Object -FilterScript { $_ -like 'Failed:*' }) -join ' ') })" }
    [pscustomobject]@{ Check = '-CheckOnly exits with 0 once the request is done'; Passed = $byLabel['Check 2'].ExitCode -eq 0 -and $byLabel['Check 2'].CheckStatus -eq 'Fulfilled'; Detail = "exit code $($byLabel['Check 2'].ExitCode), file status $($byLabel['Check 2'].CheckStatus)" }
    [pscustomobject]@{ Check = 'The run installs'; Passed = $byLabel['Run 2'].ExitCode -eq 0 -and $byLabel['Run 2'].Status -eq 'Succeeded' -and $servicesAfter.Count -eq $nodes.Count * $instanceNames.Count; Detail = "exit code $($byLabel['Run 2'].ExitCode), $($byLabel['Run 2'].Changed) step(s) changed, $($byLabel['Run 2'].Minutes) min; $($servicesAfter -join '; ')" }
    [pscustomobject]@{ Check = 'A second run changes nothing'; Passed = $byLabel['Run 3'].ExitCode -eq 0 -and $byLabel['Run 3'].Changed -eq 0; Detail = "exit code $($byLabel['Run 3'].ExitCode), $($byLabel['Run 3'].Changed) step(s) changed" }
    [pscustomobject]@{ Check = 'No secret in the logs'; Passed = -not @($results | Where-Object -FilterScript { $_.LogFindings -gt 0 }).Count; Detail = (@($results | ForEach-Object -Process { "$($_.Label): $($_.LogFindings)" }) -join '; ') }
)

$runRoot = @($results | Where-Object -FilterScript { $_.RunRoot }) | Select-Object -Last 1 -ExpandProperty RunRoot
if ($runRoot) {
    $logTarget = Join-Path -Path $resultFolder -ChildPath 'run'
    if (Test-Path -LiteralPath $logTarget) {
        Remove-Item -LiteralPath $logTarget -Recurse -Force
    }
    Copy-Item -FromSession $runSession -Path $runRoot -Destination $logTarget -Recurse -Force
    Copy-Item -FromSession $runSession -Path "C:\Packages\$packageName-wp14\*" -Destination $logTarget -Force
}

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("# Handoff run of $packageName (WP14, criterion 9)")
$lines.Add('')
$lines.Add("Run $(Get-Date -Format 'yyyy-MM-dd HH:mm') on SQLLabRUN1; definition $($definition.DefinitionName) version $($definition.Version), nodes $($nodes -join ', '), team modes $(@($definition.ExecutionModes.Keys | ForEach-Object -Process { "$_=$($definition.ExecutionModes[$_])" }) -join ', ').")
$lines.Add('')
$lines.Add('| Check | Passed | Detail |')
$lines.Add('| --- | --- | --- |')
foreach ($check in $checks) {
    $lines.Add("| $($check.Check) | $(if ($check.Passed) { 'Yes' } else { 'No' }) | $($check.Detail -replace '\|', '/') |")
}
$lines.Add('')
$lines.Add('## Request-AD.ps1 on SQLLabDC1')
$lines.Add('')
foreach ($line in @($teamOutput)) {
    $lines.Add("    $line")
}
foreach ($result in $results) {
    $lines.Add('')
    $lines.Add("## $($result.Label)")
    $lines.Add('')
    $lines.Add("Status $($result.Status), exit code $($result.ExitCode), $($result.Minutes) min.$(if ($result.Error) { " Error: $($result.Error)" })")
    foreach ($list in @(@($result.Prerequisites), @($result.Steps), @($result.Validation))) {
        if ($list.Count -gt 0) {
            $lines.Add('')
            foreach ($item in $list) {
                $lines.Add("- $item")
            }
        }
    }
}
$reportPath = Join-Path -Path $resultFolder -ChildPath 'result.md'
Set-Content -LiteralPath $reportPath -Value ($lines -join "`r`n") -Encoding utf8
& $progress "Report: $reportPath"

$failed = @($checks | Where-Object -FilterScript { -not $_.Passed })
if ($failed.Count -gt 0) {
    throw "$($failed.Count) check(s) failed: $(@($failed.Check) -join '; '). See $reportPath."
}
& $progress 'Every check passed.'
