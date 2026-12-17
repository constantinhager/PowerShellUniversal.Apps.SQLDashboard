<#
    .SYNOPSIS
        Puts the GitHub archives of the optional tools on the lab media share.

    .DESCRIPTION
        Downloads the Ola Hallengren maintenance solution, sp_WhoIsActive, and
        the First Responder Kit as GitHub branch archives on the Hyper-V host
        and copies them as MaintenanceSolution.zip, WhoIsActive.zip, and
        FirstResponderKit.zip to \\SQLLabPSU1\Media\SqlTools, the folder a
        definition names in step 8 as Tool archives (WP8 slice 4). The run
        host then installs the tools without internet (spec N5).

        The archives keep the folder name GitHub gives them, which dbatools
        recognizes. Every step can run again; -Force downloads again. Run
        elevated in PowerShell 7.4 or later on the Hyper-V host, with
        AutomatedLab installed and internet access.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER Force
        Downloads and copies the archives even when the share has them.

    .EXAMPLE
        .\lab\Publish-SqlWizardToolArchive.ps1

        Copies the three archives to \\SQLLabPSU1\Media\SqlTools.
#>
#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseUsingScopeModifierInNewRunspaces', '', Justification = 'The remote script blocks declare their values with param() and get them through -ArgumentList.')]
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [switch]
    $Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$progress = { param ([string]$Message) Write-Information -MessageData "$(Get-Date -Format 'HH:mm:ss') $Message" -InformationAction Continue }
$archives = [ordered]@{
    MaintenanceSolution = 'https://github.com/olahallengren/sql-server-maintenance-solution/archive/refs/heads/main.zip'
    WhoIsActive         = 'https://github.com/amachanic/sp_whoisactive/archive/refs/heads/master.zip'
    FirstResponderKit   = 'https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit/archive/refs/heads/main.zip'
}
$psuHost = 'SQLLabPSU1'
$shareFolder = 'C:\Shares\Media\SqlTools'

Import-Module -Name AutomatedLab -ErrorAction Stop
Import-Lab -Name $LabName -NoValidation
# A plain remote session: Invoke-LabCommand and Copy-LabFileItem hung now and then on this host (2026-12-17).
$session = New-LabPSSession -ComputerName $psuHost
$present = Invoke-Command -Session $session -ArgumentList $shareFolder -ScriptBlock {
    param ($Folder)
    $null = New-Item -Path $Folder -ItemType Directory -Force
    @(Get-ChildItem -LiteralPath $Folder -Filter '*.zip' | ForEach-Object -Process { $_.Name })
}

$download = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'SqlWizardToolArchive'
$null = New-Item -Path $download -ItemType Directory -Force
foreach ($tool in $archives.Keys) {
    $name = "$tool.zip"
    if (-not $Force -and $name -in $present) {
        & $progress "$name is already on \\$psuHost\Media\SqlTools."
        continue
    }
    $file = Join-Path -Path $download -ChildPath $name
    & $progress "Downloading $($archives[$tool])."
    Invoke-WebRequest -Uri $archives[$tool] -OutFile $file -UseBasicParsing
    & $progress "Copying $name to \\$psuHost\Media\SqlTools."
    Copy-Item -ToSession $session -Path $file -Destination (Join-Path -Path $shareFolder -ChildPath $name) -Force
}

Invoke-Command -Session $session -ArgumentList $shareFolder -ScriptBlock {
    param ($Folder)
    Get-ChildItem -LiteralPath $Folder -Filter '*.zip' | ForEach-Object -Process { [pscustomobject]@{ Name = $_.Name; SizeKB = [math]::Round($_.Length / 1KB) } }
} | Select-Object -Property Name, SizeKB | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Remove-PSSession -Session $session
