<#
    .SYNOPSIS
        Deploys or removes the SQL Server install wizard lab with AutomatedLab on Hyper-V.

    .DESCRIPTION
        Builds the LAB environment of the phase 1 plan:

        - DC1: root domain controller with a KDS root key, so gMSAs work at once.
        - PSU1: PowerShell Universal host with PowerShell 7, the media share
          (\\PSU1\Media), and a file share module feed (\\PSU1\PSRepo).
        - RUN1: run host with PowerShell 7 that reaches the SQL nodes over WinRM.
        - SQL1, SQL2: SQL nodes with data, log, and TempDB disks. SQL Server is
          not installed; the wizard's packages install it.

        All installers come from the LabSources folder, so the lab needs no
        internet access. Put the PowerShell 7 and PowerShell Universal MSI files
        in <LabSources>\SoftwarePackages before running the script.

        With -Remove the script tears the lab down again.

        The script must run elevated in Windows PowerShell 5.1 or PowerShell 7
        on the Hyper-V host, with AutomatedLab installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab. Letters and digits only.

    .PARAMETER DomainName
        FQDN of the lab's Active Directory domain.

    .PARAMETER AdminPassword
        Password of the lab installation and domain administrator account 'Install'.

    .PARAMETER OperatingSystem
        Operating system name as AutomatedLab detects it on the ISO in
        <LabSources>\ISOs. Check with Get-LabAvailableOperatingSystem.

    .PARAMETER AddressSpace
        Address space of the internal lab network.

    .PARAMETER PowerShellMsiName
        File name of the PowerShell 7 MSI in <LabSources>\SoftwarePackages,
        for example PowerShell-7.5.4-win-x64.msi.

    .PARAMETER UniversalMsiName
        File name of the PowerShell Universal MSI in <LabSources>\SoftwarePackages,
        for example PowerShellUniversal.5.6.2.msi.

    .PARAMETER Remove
        Removes the lab and all its VMs instead of deploying it.

    .EXAMPLE
        $password = Read-Host -Prompt 'Lab password' -AsSecureString
        .\lab\Deploy-SqlWizardLab.ps1 -AdminPassword $password -PowerShellMsiName 'PowerShell-7.5.4-win-x64.msi' -UniversalMsiName 'PowerShellUniversal.5.6.2.msi'

        Deploys the lab with the default lab name, domain, and operating system.

    .EXAMPLE
        .\lab\Deploy-SqlWizardLab.ps1 -Remove

        Removes the lab SqlWizardLab.
#>
[CmdletBinding(DefaultParameterSetName = 'Deploy')]
param (
    [Parameter(ParameterSetName = 'Deploy')]
    [Parameter(ParameterSetName = 'Remove')]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter(ParameterSetName = 'Deploy')]
    [ValidatePattern('^[a-z0-9-]+(\.[a-z0-9-]+)+$')]
    [string]
    $DomainName = 'sqlwizard.lab',

    [Parameter(Mandatory, ParameterSetName = 'Deploy')]
    [securestring]
    $AdminPassword,

    [Parameter(ParameterSetName = 'Deploy')]
    [string]
    $OperatingSystem = 'Windows Server 2025 Datacenter (Desktop Experience)',

    [Parameter(ParameterSetName = 'Deploy')]
    [string]
    $AddressSpace = '192.168.120.0/24',

    [Parameter(Mandatory, ParameterSetName = 'Deploy')]
    [ValidatePattern('\.msi$')]
    [string]
    $PowerShellMsiName,

    [Parameter(Mandatory, ParameterSetName = 'Deploy')]
    [ValidatePattern('\.msi$')]
    [string]
    $UniversalMsiName,

    [Parameter(Mandatory, ParameterSetName = 'Remove')]
    [switch]
    $Remove
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

Import-Module -Name AutomatedLab

if ($Remove) {
    if ((Get-Lab -List) -notcontains $LabName) {
        Write-Warning -Message "Lab '$LabName' does not exist; nothing to remove."
        return
    }

    Remove-Lab -Name $LabName -Confirm:$false
    return
}

#region Pre-flight checks
if ((Get-Lab -List) -contains $LabName) {
    throw "Lab '$LabName' already exists. Remove it first with -Remove."
}

$labSources = Get-LabSourcesLocation
$softwarePath = Join-Path -Path $labSources -ChildPath 'SoftwarePackages'
$powerShellMsiPath = Join-Path -Path $softwarePath -ChildPath $PowerShellMsiName
$universalMsiPath = Join-Path -Path $softwarePath -ChildPath $UniversalMsiName

foreach ($installerPath in $powerShellMsiPath, $universalMsiPath) {
    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
        throw "Installer not found: $installerPath"
    }
}

$availableSystems = (Get-LabAvailableOperatingSystem -Path $labSources).OperatingSystemName
if ($availableSystems -notcontains $OperatingSystem) {
    throw "Operating system '$OperatingSystem' not found in $labSources\ISOs. Available: $($availableSystems -join '; ')"
}

$plannedNames = @('DC1', 'PSU1', 'RUN1', 'SQL1', 'SQL2')
$existingNames = [System.Collections.Generic.List[string]]::new()
foreach ($existingLab in (Get-Lab -List)) {
    Import-Lab -Name $existingLab -NoValidation -ErrorAction SilentlyContinue
    (Get-LabVM).Name | ForEach-Object -Process { $existingNames.Add($_) }
}

$namePrefix = ''
if ($plannedNames | Where-Object -FilterScript { $_ -in $existingNames }) {
    do {
        $namePrefix = -join ((65..90) | Get-Random -Count 2 | ForEach-Object -Process { [char]$_ })
        $stillCollides = $plannedNames | Where-Object -FilterScript { "$namePrefix$_" -in $existingNames }
    } while ($stillCollides)

    Write-Warning -Message "VM names collide with another lab; using name prefix '$namePrefix'."
}

$existingVmPath = Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 3' |
    ForEach-Object -Process {
        $candidate = Join-Path -Path $_.DeviceID -ChildPath 'AutomatedLab-VMs'
        if (Test-Path -Path $candidate) {
            $candidate
        }
    } |
    Select-Object -First 1
#endregion

#region Lab definition
$labDefinitionParameters = @{
    Name                        = $LabName
    DefaultVirtualizationEngine = 'HyperV'
}
if ($existingVmPath) {
    $labDefinitionParameters.VmPath = $existingVmPath
}
New-LabDefinition @labDefinitionParameters

if ($namePrefix) {
    Set-LabGlobalNamePrefix -Name $namePrefix
}

$plainPassword = [System.Net.NetworkCredential]::new('', $AdminPassword).Password
Set-LabInstallationCredential -Username 'Install' -Password $plainPassword
Add-LabDomainDefinition -Name $DomainName -AdminUser 'Install' -AdminPassword $plainPassword

Add-LabVirtualNetworkDefinition -Name $LabName -AddressSpace $AddressSpace

$machineDefaults = @{
    OperatingSystem = $OperatingSystem
    DomainName      = $DomainName
    Network         = $LabName
    Processors      = 2
}

Add-LabMachineDefinition @machineDefaults -Name 'DC1' -Memory 2GB -Roles RootDC
Add-LabMachineDefinition @machineDefaults -Name 'PSU1' -Memory 4GB -Roles FileServer
Add-LabMachineDefinition @machineDefaults -Name 'RUN1' -Memory 2GB

foreach ($sqlNode in 'SQL1', 'SQL2') {
    $diskNames = foreach ($disk in @(
            @{ Suffix = 'Data'; Label = 'SQLData'; DriveLetter = 'S'; Size = 40 }
            @{ Suffix = 'Log'; Label = 'SQLLog'; DriveLetter = 'L'; Size = 20 }
            @{ Suffix = 'TempDB'; Label = 'TempDB'; DriveLetter = 'T'; Size = 20 }
        )) {
        $diskName = "$LabName-$namePrefix$sqlNode-$($disk.Suffix)"
        Add-LabDiskDefinition -Name $diskName -DiskSizeInGb $disk.Size -Label $disk.Label -DriveLetter $disk.DriveLetter -AllocationUnitSize 64KB
        $diskName
    }

    Add-LabMachineDefinition @machineDefaults -Name $sqlNode -Memory 4GB -DiskName $diskNames
}
#endregion

Install-Lab -NoValidation

#region Post-deployment configuration
$vmNames = @{}
foreach ($plannedName in $plannedNames) {
    $vmNames[$plannedName] = "$namePrefix$plannedName"
}

Invoke-LabCommand -ComputerName $vmNames.DC1 -ActivityName 'Add KDS root key for gMSAs' -ScriptBlock {
    if (-not (Get-KdsRootKey)) {
        # Back-dated so gMSAs work without the default 10-hour wait; lab only.
        $null = Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10))
    }
}

Install-LabSoftwarePackage -ComputerName $vmNames.PSU1, $vmNames.RUN1 -Path $powerShellMsiPath -CommandLine '/quiet ADD_PATH=1 ENABLE_PSREMOTING=1'
Install-LabSoftwarePackage -ComputerName $vmNames.PSU1 -Path $universalMsiPath -CommandLine '/quiet'

Invoke-LabCommand -ComputerName $vmNames.PSU1 -ActivityName 'Create media share and module feed' -ScriptBlock {
    foreach ($share in @(
            @{ Name = 'Media'; Path = 'C:\Shares\Media' }
            @{ Name = 'PSRepo'; Path = 'C:\Shares\PSRepo' }
        )) {
        $null = New-Item -Path $share.Path -ItemType Directory -Force
        if (-not (Get-SmbShare -Name $share.Name -ErrorAction SilentlyContinue)) {
            $null = New-SmbShare -Name $share.Name -Path $share.Path -FullAccess 'Domain Admins' -ReadAccess 'Domain Users', 'Domain Computers'
        }
    }
}

$sqlNodes = @($vmNames.SQL1, $vmNames.SQL2)
$winRmResults = Invoke-LabCommand -ComputerName $vmNames.RUN1 -ActivityName 'Check WinRM from the run host' -PassThru -ScriptBlock {
    foreach ($node in $using:sqlNodes) {
        [pscustomobject]@{
            Node      = $node
            Reachable = [bool](Test-WSMan -ComputerName $node -ErrorAction SilentlyContinue)
        }
    }
}

$unreachable = $winRmResults | Where-Object -FilterScript { -not $_.Reachable }
if ($unreachable) {
    throw "The run host cannot reach these nodes over WinRM: $($unreachable.Node -join ', ')"
}

Checkpoint-LabVM -All -SnapshotName 'Baseline'
#endregion

Show-LabDeploymentSummary
