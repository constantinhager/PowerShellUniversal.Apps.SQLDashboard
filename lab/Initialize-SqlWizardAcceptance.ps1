<#
    .SYNOPSIS
        Prepares the lab for the phase 1 acceptance installs (WP8) and prints the wizard input for both definitions.

    .DESCRIPTION
        Makes the lab ready for the two WP8 installs from packages that the
        app generated: a gMSA default instance on SQLLabSQL2 and a
        virtual-account named instance on SQLLabSQL1, next to the WP5 default
        instance there.

        - On SQLLabDC1: makes sure the group SQL-Admins has the lab admin as
          member and creates the gMSA sqlsvc2 that SQLLabSQL2 may retrieve.
          The virtual-account install needs no AD object.
        - On SQLLabRUN1: installs the modules of Data/PackageDependencies.psd1
          for PowerShell 7 (Pester pinned, the others in their newest version)
          and checks that the run host reaches both nodes over WinRM and reads
          the media share \\SQLLabPSU1\Media\SQL2022. The media come from
          Initialize-SqlWizardRunTest.ps1 (WP5).
        - Reads memory, logical cores, the S, L, and T volumes, and the SQL
          Server services of both nodes.
        - Takes the Hyper-V checkpoint BeforeWP8 of both nodes unless it
          exists, so a failed install can be reset with
          Restore-LabVMSnapshot -ComputerName SQLLabSQL1, SQLLabSQL2 -SnapshotName BeforeWP8.

        It then prints what to enter in the wizard for the two definitions.
        Every step can run again. Build the module first in its own process
        (pwsh -NoProfile -File .\build.ps1 -Tasks build). Run elevated in
        PowerShell 7.4 or later on the Hyper-V host, with AutomatedLab
        installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER SnapshotName
        Name of the Hyper-V checkpoint of both SQL nodes.

    .EXAMPLE
        .\lab\Initialize-SqlWizardAcceptance.ps1

        Prepares the lab and prints the wizard input for the WP8 definitions.
#>
#Requires -Version 7.4
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9-]+$')]
    [string]
    $SnapshotName = 'BeforeWP8'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
$moduleVersionPath = Get-ChildItem -Path (Join-Path -Path $repositoryRoot -ChildPath "output\module\$moduleName") -Directory -ErrorAction SilentlyContinue |
    Sort-Object -Property { [version]$_.Name } -Descending |
    Select-Object -First 1 -ExpandProperty FullName
if (-not $moduleVersionPath) {
    throw 'No built module found under output\module. Run .\build.ps1 -Tasks build first.'
}

$progress = { param ([string]$Message) Write-Information -MessageData "$(Get-Date -Format 'HH:mm:ss') $Message" -InformationAction Continue }

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    # PSFramework type data cannot be unloaded, so a session that loaded and removed PSFramework (a build run in it) cannot load it again.
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there."
}
Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue
$machines = @{ DC = 'SQLLabDC1'; PSU = 'SQLLabPSU1'; RUN = 'SQLLabRUN1'; GmsaNode = 'SQLLabSQL2'; VirtualNode = 'SQLLabSQL1' }
$missingMachines = @($machines.Values | Where-Object -FilterScript { $_ -notin (Get-LabVM).Name })
if ($missingMachines.Count -gt 0) {
    throw "Lab '$LabName' has no machine $($missingMachines -join ', ')."
}

& $progress 'Starting the lab machines if needed.'
Start-LabVM -ComputerName @($machines.Values) -Wait
Wait-LabVM -ComputerName @($machines.Values) -TimeoutInMinutes 15

$domainName = (Get-Lab).Domains[0].Name
$adminName = (Get-Lab).Domains[0].Administrator.UserName

# AutomatedLab calls Invoke-Command from its own module scope, so values go in through -ArgumentList.
& $progress "Creating the gMSA sqlsvc2 for $($machines.GmsaNode) on the domain controller."
$netBiosName = Invoke-LabCommand -ComputerName $machines.DC -ActivityName 'Create gMSA sqlsvc2' -PassThru -NoDisplay -ArgumentList $adminName, $machines.GmsaNode, $domainName -ScriptBlock {
    param ($AdminName, $SqlNode, $DomainName)
    Import-Module -Name ActiveDirectory
    if (-not (Get-ADGroup -Filter "Name -eq 'SQL-Admins'")) {
        New-ADGroup -Name 'SQL-Admins' -GroupScope Global -GroupCategory Security
    }
    Add-ADGroupMember -Identity 'SQL-Admins' -Members $AdminName

    $nodeAccount = Get-ADComputer -Identity $SqlNode
    if (-not (Get-ADServiceAccount -Filter "Name -eq 'sqlsvc2'")) {
        New-ADServiceAccount -Name 'sqlsvc2' -DNSHostName "sqlsvc2.$DomainName" -PrincipalsAllowedToRetrieveManagedPassword $nodeAccount
    }
    else {
        Set-ADServiceAccount -Identity 'sqlsvc2' -PrincipalsAllowedToRetrieveManagedPassword $nodeAccount
    }
    (Get-ADDomain).NetBIOSName
}

$requiredModules = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $moduleVersionPath -ChildPath 'Data\PackageDependencies.psd1')
# name=version installs exactly that version; name= installs the newest version (plan P13).
$moduleList = foreach ($name in $requiredModules.Keys) { '{0}={1}' -f $name, $requiredModules[$name]['RequiredVersion'] }
& $progress "Installing $($requiredModules.Keys -join ', ') on the run host and checking its access to the nodes and the media."
$runHostCheck = Invoke-LabCommand -ComputerName $machines.RUN -ActivityName 'Prepare the run host' -PassThru -NoDisplay -ArgumentList ($moduleList -join ','), @($machines.GmsaNode, $machines.VirtualNode), $machines.PSU -ScriptBlock {
    param ($ModuleList, $Nodes, $PsuHost)
    # Invoke-LabCommand runs Windows PowerShell; the run host uses PowerShell 7.
    $command = @"
foreach (`$entry in '$ModuleList' -split ',') {
    `$name, `$version = `$entry -split '='
    if (`$version) {
        if (-not (Get-Module -ListAvailable -Name `$name | Where-Object Version -eq ([version]`$version))) {
            Install-PSResource -Name `$name -Version `$version -Scope AllUsers -TrustRepository
        }
    }
    else {
        Install-PSResource -Name `$name -Scope AllUsers -TrustRepository
    }
}
"@
    & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -Command $command
    if ($LASTEXITCODE) {
        throw "Installing the required modules failed with exit code $LASTEXITCODE."
    }

    $nodeAccess = foreach ($node in $Nodes) {
        try {
            $null = Invoke-Command -ComputerName $node -ScriptBlock { [System.Environment]::MachineName } -ErrorAction Stop
            [pscustomobject]@{ Node = $node; WinRM = $true; Error = $null }
        }
        catch {
            [pscustomobject]@{ Node = $node; WinRM = $false; Error = $_.Exception.Message }
        }
    }
    [pscustomobject]@{
        Nodes = @($nodeAccess)
        Media = Test-Path -LiteralPath "\\$PsuHost\Media\SQL2022\setup.exe"
    }
}
$unreachable = @($runHostCheck.Nodes | Where-Object -FilterScript { -not $_.WinRM })
if ($unreachable.Count -gt 0) {
    throw "The run host does not reach $(($unreachable | ForEach-Object -Process { "$($_.Node) ($($_.Error))" }) -join ', ') over WinRM."
}
if (-not $runHostCheck.Media) {
    throw "The run host cannot read \\$($machines.PSU)\Media\SQL2022\setup.exe. Run .\lab\Initialize-SqlWizardRunTest.ps1 once to copy the media."
}

& $progress 'Reading the node facts.'
$facts = foreach ($node in $machines.GmsaNode, $machines.VirtualNode) {
    Invoke-LabCommand -ComputerName $node -ActivityName 'Read node facts' -PassThru -NoDisplay -ScriptBlock {
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem
        [pscustomobject]@{
            ComputerName = $env:COMPUTERNAME
            MemoryGB     = [int][math]::Round($computer.TotalPhysicalMemory / 1GB)
            LogicalCores = [int]$computer.NumberOfLogicalProcessors
            Volumes      = @(Get-Volume | Where-Object -FilterScript { $_.DriveLetter -in 'S', 'L', 'T' } | Sort-Object -Property DriveLetter | ForEach-Object -Process {
                    '{0}: {1} GB, {2} KB units' -f $_.DriveLetter, [int][math]::Round($_.Size / 1GB), ($_.AllocationUnitSize / 1KB)
                })
            SqlServices  = @(Get-CimInstance -ClassName Win32_Service -Filter "Name = 'MSSQLSERVER' OR Name LIKE 'MSSQL$%'" | ForEach-Object -Process { "$($_.Name) as $($_.StartName)" })
        }
    }
}

foreach ($node in $machines.GmsaNode, $machines.VirtualNode) {
    $vm = Get-LabVM -ComputerName $node
    if (Get-VMSnapshot -VMName $vm.ResourceName -Name $SnapshotName -ErrorAction SilentlyContinue) {
        & $progress "Checkpoint $SnapshotName of $node exists; keeping it."
    }
    else {
        & $progress "Taking checkpoint $SnapshotName of $node."
        Checkpoint-LabVM -ComputerName $node -SnapshotName $SnapshotName
    }
}

$gmsaFacts = $facts | Where-Object -FilterScript { $_.ComputerName -eq $machines.GmsaNode }
$virtualFacts = $facts | Where-Object -FilterScript { $_.ComputerName -eq $machines.VirtualNode }
Write-Information -InformationAction Continue -MessageData @"

The lab is ready for WP8.

Node facts:
$(($facts | ForEach-Object -Process { "  $($_.ComputerName): $($_.MemoryGB) GB, $($_.LogicalCores) cores; $($_.Volumes -join '; '); SQL: $(if ($_.SqlServices) { $_.SqlServices -join ', ' } else { 'none' })" }) -join "`n")

Build two definitions in the app (http://$($machines.PSU):5000/sql-install-wizard), save a version, and
download each package on step 11. Settings not listed keep their defaults.

Definition WP8-Gmsa (criterion 1):
  Step 1: topology Standalone, domain $domainName, node $($machines.GmsaNode) ($($gmsaFacts.MemoryGB) GB, $($gmsaFacts.LogicalCores) cores, or use the lookup)
  Step 2: SQL Server 2022, edition Developer, media \\$($machines.PSU)\Media\SQL2022
  Step 3: feature Engine, default instance MSSQLSERVER
  Step 4: engine and agent account gMSA $netBiosName\sqlsvc2`$, Windows authentication, sysadmin group $netBiosName\SQL-Admins
  Step 5: data S:\MSSQL\Data, log L:\MSSQL\Log, TempDB T:\MSSQL\TempDB, backup S:\MSSQL\Backup
  Step 6: port 1433, open the firewall, register the SPN

Definition WP8-Virtual (criterion 2):
  Step 1: topology Standalone, domain $domainName, node $($machines.VirtualNode) ($($virtualFacts.MemoryGB) GB, $($virtualFacts.LogicalCores) cores, or use the lookup)
  Step 2: SQL Server 2022, edition Developer, media \\$($machines.PSU)\Media\SQL2022
  Step 3: feature Engine, named instance VA
  Step 4: engine and agent account virtual account, Windows authentication, sysadmin group $netBiosName\SQL-Admins
  Step 5: data S:\MSSQL_VA\Data, log L:\MSSQL_VA\Log, TempDB T:\MSSQL_VA\TempDB, backup S:\MSSQL_VA\Backup
  Step 6: port 14330 (the WP5 instance has 1433), open the firewall, register the SPN

Then run each downloaded package with:
  .\lab\Invoke-SqlWizardAcceptanceRun.ps1 -PackagePath <downloaded zip>
"@
