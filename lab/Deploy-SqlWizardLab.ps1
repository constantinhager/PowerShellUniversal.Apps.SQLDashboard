<#
    .SYNOPSIS
        Deploys, completes, or removes the SQL Server install wizard lab with AutomatedLab on Hyper-V.

    .DESCRIPTION
        Builds the LAB environment of the phase 1 plan. Every machine name has
        the prefix SQLLab:

        - SQLLabDC1: root domain controller with a KDS root key, so gMSAs work
          at once.
        - SQLLabPSU1: PowerShell Universal host with PowerShell 7, the media
          share (\\SQLLabPSU1\Media), and a file share module feed
          (\\SQLLabPSU1\PSRepo).
        - SQLLabRUN1: run host with PowerShell 7 that reaches the SQL nodes over
          WinRM.
        - SQLLabSQL1, SQLLabSQL2: SQL nodes with data, log, and TempDB disks.
          SQL Server is not installed; the wizard's packages install it.

        The installers come from the LabSources folder. Put the PowerShell 7
        and PowerShell Universal MSI files in <LabSources>\SoftwarePackages
        before running the script. The lab network uses NAT, so every machine
        has outbound internet access through the Hyper-V host. PowerShell
        Universal needs it for the free Devolutions developer license, which
        is requested in the PSU first-run wizard on SQLLabPSU1 itself.

        When the lab already exists, the script imports it and runs only the
        post-deployment steps again. Every step skips work that is already
        done, so a failed run can be repeated without removing the lab. Remove
        the lab only when Install-Lab itself failed, or with -Remove to tear it
        down.

        The script must run elevated in Windows PowerShell 5.1 or PowerShell 7
        on the Hyper-V host, with AutomatedLab installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab. Letters and digits only.

    .PARAMETER DomainName
        FQDN of the lab's Active Directory domain. Used only for a new lab.

    .PARAMETER AdminPassword
        Password of the lab installation and domain administrator account
        'Install'. Required only for a new lab.

    .PARAMETER OperatingSystem
        Operating system name as AutomatedLab detects it on the ISO in
        <LabSources>\ISOs. Check with Get-LabAvailableOperatingSystem. Used
        only for a new lab.

    .PARAMETER AddressSpace
        Address space of the internal lab network. Used only for a new lab.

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
        .\lab\Deploy-SqlWizardLab.ps1 -PowerShellMsiName 'PowerShell-7.5.4-win-x64.msi' -UniversalMsiName 'PowerShellUniversal.5.6.2.msi'

        Completes an existing lab after a failed post-deployment step.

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

    [Parameter(ParameterSetName = 'Deploy')]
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

$labExists = (Get-Lab -List) -contains $LabName

if ($Remove) {
    if (-not $labExists) {
        Write-Warning -Message "Lab '$LabName' does not exist; nothing to remove."
        return
    }

    Remove-Lab -Name $LabName -Confirm:$false
    return
}

function Install-SqlLabMsi {
    <#
        Installs an MSI on each machine unless a product matching
        DisplayNamePattern is already installed. Waits until Windows Installer
        is idle before each attempt and retries, because a busy installer
        fails with error 1618.
    #>
    param (
        [string[]] $ComputerName,
        [string] $Path,
        [string] $CommandLine,
        [string] $DisplayNamePattern
    )

    $testInstalled = {
        param ($Pattern)
        $uninstallKeys = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        [bool](Get-ItemProperty -Path $uninstallKeys -ErrorAction SilentlyContinue |
                Where-Object -FilterScript { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like $Pattern })
    }

    $waitForInstaller = {
        $deadline = (Get-Date).AddMinutes(30)
        $mutex = $null
        while ([System.Threading.Mutex]::TryOpenExisting('Global\_MSIExecute', [ref] $mutex)) {
            $mutex.Dispose()
            if ((Get-Date) -gt $deadline) {
                throw 'Windows Installer has been busy for 30 minutes.'
            }
            Start-Sleep -Seconds 15
        }
    }

    $packageName = Split-Path -Path $Path -Leaf
    foreach ($computer in $ComputerName) {
        $isInstalled = Invoke-LabCommand -ComputerName $computer -ActivityName "Check $packageName" -ScriptBlock $testInstalled -ArgumentList $DisplayNamePattern -PassThru -NoDisplay
        if ($isInstalled) {
            Write-Verbose -Message "$packageName is already installed on $computer."
            continue
        }

        $maxAttempts = 3
        for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
            Invoke-LabCommand -ComputerName $computer -ActivityName 'Wait for Windows Installer' -ScriptBlock $waitForInstaller -NoDisplay
            try {
                Install-LabSoftwarePackage -ComputerName $computer -Path $Path -CommandLine $CommandLine -ExpectedReturnCodes 0, 3010 -ErrorAction Stop
            }
            catch {
                if ($attempt -eq $maxAttempts) {
                    throw
                }
                Write-Warning -Message "Installing $packageName on $computer failed (attempt $attempt of $maxAttempts): $($_.Exception.Message)"
            }

            # An installer can restart WinRM and break the cached session; reconnect before checking.
            Remove-LabPSSession -ComputerName $computer
            Wait-LabVM -ComputerName $computer -TimeoutInMinutes 10

            if (Invoke-LabCommand -ComputerName $computer -ActivityName "Check $packageName" -ScriptBlock $testInstalled -ArgumentList $DisplayNamePattern -PassThru -NoDisplay) {
                break
            }
            if ($attempt -eq $maxAttempts) {
                throw "$packageName is still not installed on $computer after $maxAttempts attempts."
            }
        }
    }
}

#region Pre-flight checks
$labSources = Get-LabSourcesLocation
$softwarePath = Join-Path -Path $labSources -ChildPath 'SoftwarePackages'
$powerShellMsiPath = Join-Path -Path $softwarePath -ChildPath $PowerShellMsiName
$universalMsiPath = Join-Path -Path $softwarePath -ChildPath $UniversalMsiName

foreach ($installerPath in $powerShellMsiPath, $universalMsiPath) {
    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
        throw "Installer not found: $installerPath"
    }
}

$namePrefix = 'SQLLab'
$vmNames = @{}
foreach ($role in 'DC1', 'PSU1', 'RUN1', 'SQL1', 'SQL2') {
    $vmNames[$role] = "$namePrefix$role"
}

if (-not $labExists) {
    if (-not $AdminPassword) {
        throw "Lab '$LabName' does not exist yet; -AdminPassword is required to deploy it."
    }

    $availableSystems = (Get-LabAvailableOperatingSystem -Path $labSources).OperatingSystemName
    if ($availableSystems -notcontains $OperatingSystem) {
        throw "Operating system '$OperatingSystem' not found in $labSources\ISOs. Available: $($availableSystems -join '; ')"
    }
}
#endregion

#region Lab definition and deployment
if ($labExists) {
    Write-Information -MessageData "Lab '$LabName' exists; importing it and repeating the post-deployment steps." -InformationAction Continue
    Import-Lab -Name $LabName -NoValidation
    Start-LabVM -All -Wait
}
else {
    $existingVmPath = Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 3' |
        ForEach-Object -Process {
            $candidate = Join-Path -Path $_.DeviceID -ChildPath 'AutomatedLab-VMs'
            if (Test-Path -Path $candidate) {
                $candidate
            }
        } |
        Select-Object -First 1

    $labDefinitionParameters = @{
        Name                        = $LabName
        DefaultVirtualizationEngine = 'HyperV'
    }
    if ($existingVmPath) {
        $labDefinitionParameters.VmPath = $existingVmPath
    }
    New-LabDefinition @labDefinitionParameters

    $plainPassword = [System.Net.NetworkCredential]::new('', $AdminPassword).Password
    Set-LabInstallationCredential -Username 'Install' -Password $plainPassword
    Add-LabDomainDefinition -Name $DomainName -AdminUser 'Install' -AdminPassword $plainPassword

    Add-LabVirtualNetworkDefinition -Name $LabName -AddressSpace $AddressSpace -UseNat

    $machineDefaults = @{
        OperatingSystem = $OperatingSystem
        DomainName      = $DomainName
        Network         = $LabName
        Processors      = 2
    }

    Add-LabMachineDefinition @machineDefaults -Name $vmNames.DC1 -Memory 2GB -Roles RootDC
    Add-LabMachineDefinition @machineDefaults -Name $vmNames.PSU1 -Memory 4GB -Roles FileServer
    Add-LabMachineDefinition @machineDefaults -Name $vmNames.RUN1 -Memory 2GB

    foreach ($sqlNode in $vmNames.SQL1, $vmNames.SQL2) {
        $diskNames = foreach ($disk in @(
                @{ Suffix = 'Data'; Label = 'SQLData'; DriveLetter = 'S'; Size = 40 }
                @{ Suffix = 'Log'; Label = 'SQLLog'; DriveLetter = 'L'; Size = 20 }
                @{ Suffix = 'TempDB'; Label = 'TempDB'; DriveLetter = 'T'; Size = 20 }
            )) {
            $diskName = "$LabName-$sqlNode-$($disk.Suffix)"
            Add-LabDiskDefinition -Name $diskName -DiskSizeInGb $disk.Size -Label $disk.Label -DriveLetter $disk.DriveLetter -AllocationUnitSize 64KB
            $diskName
        }

        Add-LabMachineDefinition @machineDefaults -Name $sqlNode -Memory 4GB -DiskName $diskNames
    }

    Install-Lab -NoValidation
}
#endregion

#region Post-deployment configuration (every step is safe to repeat)
Invoke-LabCommand -ComputerName $vmNames.DC1 -ActivityName 'Add KDS root key for gMSAs' -ScriptBlock {
    if (-not (Get-KdsRootKey)) {
        # Back-dated so gMSAs work without the default 10-hour wait; lab only.
        $null = Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10))
    }
}

# The Devolutions developer license is requested online from the PSU host.
if (-not (Test-LabMachineInternetConnectivity -ComputerName $vmNames.PSU1)) {
    throw "$($vmNames.PSU1) has no internet access. A lab created before the network used NAT cannot be changed in place: remove it with -Remove and deploy it again."
}

# No ENABLE_PSREMOTING: it restarts WinRM mid-install, and nothing connects to a PowerShell 7 endpoint on these hosts.
Install-SqlLabMsi -ComputerName $vmNames.PSU1, $vmNames.RUN1 -Path $powerShellMsiPath -CommandLine '/quiet ADD_PATH=1' -DisplayNamePattern 'PowerShell 7*'
Install-SqlLabMsi -ComputerName $vmNames.PSU1 -Path $universalMsiPath -CommandLine '/quiet' -DisplayNamePattern 'PowerShell Universal*'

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
    # PSU runs as LocalSystem. On its own host's share it connects as NT AUTHORITY\SYSTEM,
    # not as the computer account, so the feed needs SYSTEM for Manage > Modules.
    if (-not (Get-SmbShareAccess -Name 'PSRepo' | Where-Object -FilterScript { $_.AccountName -eq 'NT AUTHORITY\SYSTEM' })) {
        $null = Grant-SmbShareAccess -Name 'PSRepo' -AccountName 'NT AUTHORITY\SYSTEM' -AccessRight Read -Force
    }
}

# AutomatedLab calls Invoke-Command from its own module scope, so $using: cannot see this script's variables.
$winRmResults = Invoke-LabCommand -ComputerName $vmNames.RUN1 -ActivityName 'Check WinRM from the run host' -PassThru -ArgumentList $vmNames.SQL1, $vmNames.SQL2 -ScriptBlock {
    foreach ($node in $args) {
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

$allVmNames = @($vmNames.Values)
if (-not (Get-LabVMSnapshot -ComputerName $allVmNames -SnapshotName 'Baseline' -ErrorAction SilentlyContinue)) {
    Checkpoint-LabVM -ComputerName $allVmNames -SnapshotName 'Baseline'
}
#endregion

Show-LabDeploymentSummary
