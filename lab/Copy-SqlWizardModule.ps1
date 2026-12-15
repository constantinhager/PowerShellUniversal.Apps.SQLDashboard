<#
    .SYNOPSIS
        Copies the built module to the PowerShell Universal host of the lab.

    .DESCRIPTION
        Copies the newest built version of PowerShellUniversal.Apps.SQLDashboard
        from output\module into
        C:\ProgramData\UniversalAutomation\Repository\Modules\<name>\<version>
        on the lab's PSU host, where PSU loads the .universal folder. The
        script stops the PowerShell Universal service and its host processes
        first, because they keep the module's DLLs loaded and locked. It then
        replaces the version folder, never editing it in place, copies the
        newest built PSFramework version the module requires next to it, and starts
        PSU again, because PSU picks up a copied module only when it starts.
        Before the start it imports the copied module in a new PowerShell 7
        process on the PSU host, with PSU's module folder first in the module
        path, and reports the full error when the import fails; PSU itself
        only logs that the module could not be loaded.

        Build the module first in its own process, for example with
        pwsh -NoProfile -File .\build.ps1 -Tasks build; a session that ran the
        build cannot load AutomatedLab's PSFramework. The script must
        run elevated on the Hyper-V host, with AutomatedLab installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER ModuleVersionPath
        Path of the built module's version folder. Defaults to the newest
        version folder under output\module\PowerShellUniversal.Apps.SQLDashboard.

    .EXAMPLE
        .\lab\Copy-SqlWizardModule.ps1

        Copies the newest built module to SQLLabPSU1 of the lab SqlWizardLab.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [string]
    $ModuleVersionPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

if (-not $ModuleVersionPath) {
    $builtModulePath = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "output\module\$moduleName"
    $ModuleVersionPath = Get-ChildItem -Path $builtModulePath -Directory -ErrorAction SilentlyContinue |
        Sort-Object -Property { [version]$_.Name } -Descending |
        Select-Object -First 1 -ExpandProperty FullName

    if (-not $ModuleVersionPath) {
        throw "No built module found under $builtModulePath. Run .\build.ps1 -Tasks build first."
    }
}

if (-not (Test-Path -LiteralPath (Join-Path -Path $ModuleVersionPath -ChildPath '.universal\dashboards.ps1'))) {
    throw "$ModuleVersionPath has no .universal\dashboards.ps1; it is not a built app module."
}

$version = Split-Path -Path $ModuleVersionPath -Leaf
$destinationFolder = "C:\ProgramData\UniversalAutomation\Repository\Modules\$moduleName"

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    # PSFramework type data cannot be unloaded, so a session that loaded and removed PSFramework (a build run in it) cannot load it again.
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there; run the build in its own process: pwsh -NoProfile -File .\build.ps1 -Tasks build"
}
Import-Lab -Name $LabName -NoValidation

$psuHost = 'SQLLabPSU1'
if ((Get-LabVM).Name -notcontains $psuHost) {
    throw "Lab '$LabName' has no machine $psuHost."
}

Write-Information -MessageData "Starting $psuHost if needed and waiting until it is reachable." -InformationAction Continue
Start-LabVM -ComputerName $psuHost -Wait
Wait-LabVM -ComputerName $psuHost -TimeoutInMinutes 10

Write-Information -MessageData 'Stopping PowerShell Universal and removing the old module folder.' -InformationAction Continue
# AutomatedLab calls Invoke-Command from its own module scope, so $using: cannot see this script's variables.
# PSU host processes keep the module's DLLs loaded, so PSU must stop before the old folder can be removed.
Invoke-LabCommand -ComputerName $psuHost -ActivityName "Stop PowerShell Universal and remove $moduleName $version" -ArgumentList $destinationFolder, $version -ScriptBlock {
    param ($DestinationFolder, $Version)

    # Stop-Service waits forever on a service that hangs in StopPending; wait with a limit instead.
    Stop-Service -Name PowerShellUniversal -NoWait
    $deadline = (Get-Date).AddMinutes(2)
    while ((Get-Service -Name PowerShellUniversal).Status -ne 'Stopped' -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
    }

    $deadline = (Get-Date).AddMinutes(1)
    while ($universalProcesses = Get-Process -Name 'Universal.Server', 'PowerShellUniversal.Host' -ErrorAction SilentlyContinue) {
        if ((Get-Date) -gt $deadline) {
            $universalProcesses | ForEach-Object -Process { Stop-Process -Id $_.Id -Force }
            break
        }
        Start-Sleep -Seconds 2
    }

    $versionFolder = Join-Path -Path $DestinationFolder -ChildPath $Version
    if (Test-Path -LiteralPath $versionFolder) {
        Remove-Item -LiteralPath $versionFolder -Recurse -Force
    }
    $null = New-Item -Path $DestinationFolder -ItemType Directory -Force
}

Write-Information -MessageData "Copying $ModuleVersionPath to $psuHost." -InformationAction Continue
Copy-LabFileItem -Path $ModuleVersionPath -ComputerName $psuHost -DestinationFolderPath $destinationFolder -Recurse

# The app imports the modules of Data\AppDependencies.psd1 itself, in at least their MinimumVersion; PSU loads them from the same repository folder.
# The build fetches the newest version into output\RequiredModules, and that one is copied.
$appDependencies = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $ModuleVersionPath -ChildPath 'Data\AppDependencies.psd1')
foreach ($dependencyName in @($appDependencies.Keys)) {
    $requirement = [pscustomobject]@{ ModuleName = $dependencyName; ModuleVersion = $appDependencies[$dependencyName].MinimumVersion }
    $dependencyRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "output\RequiredModules\$($requirement.ModuleName)"
    $dependency = Get-ChildItem -Path $dependencyRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object -FilterScript { $_.Name -as [version] -and [version]$_.Name -ge [version]$requirement.ModuleVersion } |
        Sort-Object -Property { [version]$_.Name } -Descending |
        Select-Object -First 1
    if (-not $dependency) {
        throw "$($requirement.ModuleName) $($requirement.ModuleVersion) or later is missing under output\RequiredModules. Run pwsh -NoProfile -File .\build.ps1 -ResolveDependency -Tasks build first."
    }
    $dependencyFolder = "C:\ProgramData\UniversalAutomation\Repository\Modules\$($requirement.ModuleName)"
    Write-Information -MessageData "Copying $($requirement.ModuleName) $($dependency.Name) to $psuHost." -InformationAction Continue
    Invoke-LabCommand -ComputerName $psuHost -ActivityName "Replace $($requirement.ModuleName) $($dependency.Name)" -NoDisplay -ArgumentList $dependencyFolder, $dependency.Name -ScriptBlock {
        param ($DependencyFolder, $Version)
        $versionFolder = Join-Path -Path $DependencyFolder -ChildPath $Version
        if (Test-Path -LiteralPath $versionFolder) {
            Remove-Item -LiteralPath $versionFolder -Recurse -Force
        }
        $null = New-Item -Path $DependencyFolder -ItemType Directory -Force
    }
    Copy-LabFileItem -Path $dependency.FullName -ComputerName $psuHost -DestinationFolderPath $dependencyFolder -Recurse
}
Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Verify copied module' -PassThru -ArgumentList $destinationFolder, $version, $moduleName -ScriptBlock {
    param ($DestinationFolder, $Version, $ModuleName)
    $versionFolder = Join-Path -Path $DestinationFolder -ChildPath $Version
    [pscustomobject]@{
        Path         = $versionFolder
        HasManifest  = Test-Path -LiteralPath (Join-Path -Path $versionFolder -ChildPath "$ModuleName.psd1")
        HasUniversal = Test-Path -LiteralPath (Join-Path -Path $versionFolder -ChildPath '.universal\dashboards.ps1')
    }
}

# PSU logs only "could not be loaded" when the import fails; a separate process shows the real error.
Write-Information -MessageData "Importing $moduleName in a new PowerShell 7 process on $psuHost." -InformationAction Continue
$importCheck = Invoke-LabCommand -ComputerName $psuHost -ActivityName "Import $moduleName" -PassThru -NoDisplay -ArgumentList $moduleName -ScriptBlock {
    param ($ModuleName)

    $command = @"
`$env:PSModulePath = 'C:\ProgramData\UniversalAutomation\Repository\Modules;' + `$env:PSModulePath
try {
    Import-Module -Name '$ModuleName' -ErrorAction Stop
    'Succeeded'
}
catch {
    'Failed'
    `$exception = `$_.Exception
    while (`$exception) {
        '{0}: {1}' -f `$exception.GetType().FullName, `$exception.Message
        `$exception = `$exception.InnerException
    }
    `$_.ScriptStackTrace
}
"@
    & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -Command $command 2>&1 |
        ForEach-Object -Process { "$_" }
}
$importCheck = @($importCheck)
if ($importCheck.Count -eq 0 -or $importCheck[0] -ne 'Succeeded') {
    # PSU still starts, so the lab is not left without its service.
    Write-Warning -Message "$moduleName does not import on $psuHost, so PSU cannot load the app:`n$($importCheck -join "`n")"
}

# PSU picks up a module copied into Repository\Modules only when it starts.
Write-Information -MessageData 'Starting PowerShell Universal and waiting for port 5000.' -InformationAction Continue
Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Start PowerShell Universal' -ScriptBlock {
    Start-Service -Name PowerShellUniversal
    $deadline = (Get-Date).AddMinutes(3)
    while (-not (Test-NetConnection -ComputerName localhost -Port 5000 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
        if ((Get-Date) -gt $deadline) {
            throw 'PowerShell Universal did not listen on port 5000 within 3 minutes of the start.'
        }
        Start-Sleep -Seconds 5
    }
}
