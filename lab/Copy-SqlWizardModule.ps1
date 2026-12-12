<#
    .SYNOPSIS
        Copies the built module to the PowerShell Universal host of the lab.

    .DESCRIPTION
        Copies the newest built version of PowerShellUniversal.Apps.SQLDashboard
        from output\module into
        C:\ProgramData\UniversalAutomation\Repository\Modules\<name>\<version>
        on the lab's PSU host, where PSU loads the .universal folder. An existing
        folder of the same version is replaced, never edited in place. The
        script then restarts the PowerShell Universal service, because PSU
        picks up a copied module only after a restart.

        Build the module first with .\build.ps1 -Tasks build. The script must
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

Import-Module -Name AutomatedLab
Import-Lab -Name $LabName -NoValidation

$psuHost = 'SQLLabPSU1'
if ((Get-LabVM).Name -notcontains $psuHost) {
    throw "Lab '$LabName' has no machine $psuHost."
}

# AutomatedLab calls Invoke-Command from its own module scope, so $using: cannot see this script's variables.
Invoke-LabCommand -ComputerName $psuHost -ActivityName "Remove $moduleName $version" -ArgumentList $destinationFolder, $version -ScriptBlock {
    param ($DestinationFolder, $Version)
    $versionFolder = Join-Path -Path $DestinationFolder -ChildPath $Version
    if (Test-Path -LiteralPath $versionFolder) {
        Remove-Item -LiteralPath $versionFolder -Recurse -Force
    }
    $null = New-Item -Path $DestinationFolder -ItemType Directory -Force
}

Copy-LabFileItem -Path $ModuleVersionPath -ComputerName $psuHost -DestinationFolderPath $destinationFolder -Recurse

Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Verify copied module' -PassThru -ArgumentList $destinationFolder, $version, $moduleName -ScriptBlock {
    param ($DestinationFolder, $Version, $ModuleName)
    $versionFolder = Join-Path -Path $DestinationFolder -ChildPath $Version
    [pscustomobject]@{
        Path         = $versionFolder
        HasManifest  = Test-Path -LiteralPath (Join-Path -Path $versionFolder -ChildPath "$ModuleName.psd1")
        HasUniversal = Test-Path -LiteralPath (Join-Path -Path $versionFolder -ChildPath '.universal\dashboards.ps1')
    }
}

# PSU does not pick up a module copied into Repository\Modules until the service restarts.
Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Restart PowerShell Universal' -ScriptBlock {
    Restart-Service -Name PowerShellUniversal
    $deadline = (Get-Date).AddMinutes(3)
    while (-not (Test-NetConnection -ComputerName localhost -Port 5000 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
        if ((Get-Date) -gt $deadline) {
            throw 'PowerShell Universal did not listen on port 5000 within 3 minutes of the restart.'
        }
        Start-Sleep -Seconds 5
    }
}
