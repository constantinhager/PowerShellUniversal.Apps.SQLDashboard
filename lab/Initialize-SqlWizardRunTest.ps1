<#
    .SYNOPSIS
        Prepares the lab for an orchestrator run and copies a generated package to the run host.

    .DESCRIPTION
        Makes the lab ready for the WP5 acceptance run on LAB (plan P12):

        - On SQLLabDC1: creates the group SQL-Admins with the lab admin as
          member, and the gMSA sqlsvc1 that SQLLabSQL1 may retrieve.
        - On SQLLabPSU1: copies the SQL Server 2022 media from an ISO in the
          LabSources to the media share \\SQLLabPSU1\Media\SQL2022, unless
          setup.exe is already there. No internet access is needed (spec N5).
        - On SQLLabRUN1: installs the newest dbatools and PSFramework and the
          pinned Pester version for PowerShell 7.
        - Reads memory and cores of SQLLabSQL1, generates the package of a
          standalone definition for SQLLabSQL1 with the built module, copies it
          to SQLLabRUN1, and extracts it to C:\Packages.

        Every step can run again. Build the module first in its own process, for example with
        pwsh -NoProfile -File .\build.ps1 -Tasks build; a session that ran the
        build cannot load AutomatedLab's PSFramework. Run elevated in PowerShell 7.4 or later on
        the Hyper-V host, with AutomatedLab installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER SqlIsoPath
        SQL Server 2022 ISO on the Hyper-V host. Defaults to the first
        *sql_server_2022*.iso in <LabSources>\ISOs. Any SQL Server 2022 media
        works: the package installs the edition of the definition.

    .EXAMPLE
        .\lab\Initialize-SqlWizardRunTest.ps1

        Prepares the lab and prints the commands to run on SQLLabRUN1.
#>
#Requires -Version 7.4
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [string]
    $SqlIsoPath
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
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there; run the build in its own process: pwsh -NoProfile -File .\build.ps1 -Tasks build"
}
Import-Lab -Name $LabName -NoValidation
$machines = @{ DC = 'SQLLabDC1'; PSU = 'SQLLabPSU1'; RUN = 'SQLLabRUN1'; SQL = 'SQLLabSQL1' }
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
& $progress 'Creating the group SQL-Admins and the gMSA sqlsvc1 on the domain controller.'
$netBiosName = Invoke-LabCommand -ComputerName $machines.DC -ActivityName 'Create SQL-Admins and gMSA sqlsvc1' -PassThru -NoDisplay -ArgumentList $adminName, $machines.SQL, $domainName -ScriptBlock {
    param ($AdminName, $SqlNode, $DomainName)
    Import-Module -Name ActiveDirectory
    if (-not (Get-ADGroup -Filter "Name -eq 'SQL-Admins'")) {
        New-ADGroup -Name 'SQL-Admins' -GroupScope Global -GroupCategory Security
    }
    Add-ADGroupMember -Identity 'SQL-Admins' -Members $AdminName

    $nodeAccount = Get-ADComputer -Identity $SqlNode
    if (-not (Get-ADServiceAccount -Filter "Name -eq 'sqlsvc1'")) {
        New-ADServiceAccount -Name 'sqlsvc1' -DNSHostName "sqlsvc1.$DomainName" -PrincipalsAllowedToRetrieveManagedPassword $nodeAccount
    }
    else {
        Set-ADServiceAccount -Identity 'sqlsvc1' -PrincipalsAllowedToRetrieveManagedPassword $nodeAccount
    }
    (Get-ADDomain).NetBIOSName
}

& $progress 'Checking the SQL Server 2022 media on the media share.'
$mediaReady = Invoke-LabCommand -ComputerName $machines.PSU -ActivityName 'Check SQL Server 2022 media' -PassThru -NoDisplay -ScriptBlock {
    # An earlier version of this script used the web installer, which hangs on a hidden dialog; clean up after it.
    Get-Process -Name 'SQL2022-SSEI-*' -ErrorAction SilentlyContinue | Stop-Process -Force
    Remove-Item -LiteralPath 'C:\Temp\SqlMediaDownload' -Recurse -Force -ErrorAction SilentlyContinue
    Test-Path -LiteralPath 'C:\Shares\Media\SQL2022\setup.exe'
}
if (-not $mediaReady) {
    $isoFolder = Join-Path -Path (Get-LabSourcesLocation) -ChildPath 'ISOs'
    if (-not $SqlIsoPath) {
        $SqlIsoPath = Get-ChildItem -Path $isoFolder -Filter '*sql_server_2022*.iso' -File | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $SqlIsoPath -or -not (Test-Path -LiteralPath $SqlIsoPath -PathType Leaf)) {
        throw "No SQL Server 2022 ISO found. Put one into $isoFolder or pass -SqlIsoPath."
    }

    & $progress "Copying the media of $(Split-Path -Path $SqlIsoPath -Leaf) to \\$($machines.PSU)\Media\SQL2022."
    $isoDrive = Mount-LabIsoImage -ComputerName $machines.PSU -IsoPath $SqlIsoPath -PassThru
    try {
        Invoke-LabCommand -ComputerName $machines.PSU -ActivityName 'Copy SQL Server 2022 media' -NoDisplay -ArgumentList ([string]$isoDrive.DriveLetter) -ScriptBlock {
            param ($DriveLetter)
            $source = $DriveLetter.TrimEnd(':', '\') + ':\'
            $target = 'C:\Shares\Media\SQL2022'
            # /A-:R drops the read-only flag that every file on a DVD image carries.
            $null = robocopy $source $target /E /A-:R /R:2 /W:5 /NFL /NDL /NP /NJH
            if ($LASTEXITCODE -ge 8) {
                throw "robocopy failed with exit code $LASTEXITCODE."
            }
            if (-not (Test-Path -LiteralPath (Join-Path -Path $target -ChildPath 'setup.exe'))) {
                throw "$target has no setup.exe after the copy."
            }
        }
    }
    finally {
        Dismount-LabIsoImage -ComputerName $machines.PSU
    }
}

$requiredModules = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $moduleVersionPath -ChildPath 'Data\PackageDependencies.psd1')
# name=version installs exactly that version; name= installs the newest version (plan P13).
$moduleList = foreach ($name in $requiredModules.Keys) { '{0}={1}' -f $name, $requiredModules[$name]['RequiredVersion'] }
& $progress "Installing $($requiredModules.Keys -join ', ') on the run host (Pester pinned, the others in their newest version)."
Invoke-LabCommand -ComputerName $machines.RUN -ActivityName 'Install required modules for PowerShell 7' -NoDisplay -ArgumentList ($moduleList -join ',') -ScriptBlock {
    param ($ModuleList)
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
}
& $progress "Reading memory and cores of $($machines.SQL)."
$facts = Invoke-LabCommand -ComputerName $machines.SQL -ActivityName 'Read node facts' -PassThru -NoDisplay -ScriptBlock {
    $computer = Get-CimInstance -ClassName Win32_ComputerSystem
    [pscustomobject]@{ MemoryGB = [int][math]::Round($computer.TotalPhysicalMemory / 1GB); LogicalCores = [int]$computer.NumberOfLogicalProcessors }
}

& $progress 'Generating the package with the built module.'
$workRoot = Join-Path -Path $repositoryRoot -ChildPath 'output\lab-run'
if (Test-Path -LiteralPath $workRoot) {
    Remove-Item -LiteralPath $workRoot -Recurse -Force
}
$answers = @{
    domain             = $domainName
    edition            = 'Developer'
    mediaPath          = "\\$($machines.PSU)\Media\SQL2022"
    features           = @('Engine')
    instanceName       = 'MSSQLSERVER'
    collation          = 'Latin1_General_CI_AS'
    engineAccount      = @{ type = 'Gmsa'; name = "$netBiosName\sqlsvc1`$" }
    agentAccount       = @{ type = 'Gmsa'; name = "$netBiosName\sqlsvc1`$" }
    authenticationMode = 'Windows'
    sysadminGroups     = @("$netBiosName\SQL-Admins")
    dataPath           = 'S:\MSSQL\Data'
    logPath            = 'L:\MSSQL\Log'
    tempDbPath         = 'T:\MSSQL\TempDB'
    backupPath         = 'S:\MSSQL\Backup'
    tcpPort            = 1433
    openFirewall       = $true
    registerSpn        = $true
    errorLogCount      = 12
}
$node = @{ ComputerName = $machines.SQL; MemoryGB = $facts.MemoryGB; LogicalCores = $facts.LogicalCores; Volumes = @(@{ Letter = 'S'; SizeGB = 40 }, @{ Letter = 'L'; SizeGB = 20 }, @{ Letter = 'T'; SizeGB = 20 }) }

# AutomatedLab has loaded its own PSFramework, possibly older than the module needs; generate in a new process.
$null = New-Item -Path $workRoot -ItemType Directory -Force
$resultPath = Join-Path -Path $workRoot -ChildPath 'package.json'
$generator = {
    param ($ModuleManifest, $RequiredModulesPath, $WorkRoot, $Answers, $Node, $ResultPath)
    $ErrorActionPreference = 'Stop'
    $env:PSModulePath = $RequiredModulesPath + [System.IO.Path]::PathSeparator + $env:PSModulePath
    $module = Import-Module -Name $ModuleManifest -PassThru
    $package = & $module {
        param ($WorkRoot, $Answers, $Node)
        $databasePath = Join-Path -Path $WorkRoot -ChildPath 'wizard.db'
        $null = Update-SqlWizardDatabase -DatabasePath $databasePath
        $context = New-SqlWizardDataContext -UserName 'lab' -Role 'Administrator' -DatabasePath $databasePath
        $customer = New-SqlWizardCustomer -Context $context -Name 'Lab'
        $definition = New-SqlWizardDefinition -Context $context -CustomerId $customer.Id -Name 'Lab-Standalone' -Owner 'Lab'
        $version = Save-SqlWizardDefinitionVersion -Context $context -DefinitionId $definition.Id -Topology 'Standalone' -SqlVersion '2022' -Answers $Answers -Node @($Node)
        New-SqlWizardPackage -Context $context -DefinitionVersionId $version.Id -OutputPath (Join-Path -Path $WorkRoot -ChildPath 'packages')
    } $WorkRoot $Answers $Node
    $package | Select-Object -Property FilePath, ContentHash | ConvertTo-Json | Set-Content -LiteralPath $ResultPath
}
$generatorArguments = @(
    (Join-Path -Path $moduleVersionPath -ChildPath "$moduleName.psd1")
    (Join-Path -Path $repositoryRoot -ChildPath 'output\RequiredModules')
    $workRoot, $answers, $node, $resultPath
)
& (Join-Path -Path $PSHOME -ChildPath 'pwsh.exe') -NoProfile -NonInteractive -Command $generator -args $generatorArguments
if ($LASTEXITCODE -or -not (Test-Path -LiteralPath $resultPath)) {
    throw 'Generating the package failed; see the error above.'
}
$package = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json

$packageName = [System.IO.Path]::GetFileNameWithoutExtension($package.FilePath)
& $progress "Copying $packageName to $($machines.RUN)."
Invoke-LabCommand -ComputerName $machines.RUN -ActivityName 'Prepare C:\Packages' -NoDisplay -ScriptBlock {
    $null = New-Item -Path 'C:\Packages' -ItemType Directory -Force
}
Copy-LabFileItem -Path $package.FilePath -ComputerName $machines.RUN -DestinationFolderPath 'C:\Packages'
Invoke-LabCommand -ComputerName $machines.RUN -ActivityName 'Extract the package' -NoDisplay -ArgumentList $packageName -ScriptBlock {
    param ($PackageName)
    $target = Join-Path -Path 'C:\Packages' -ChildPath $PackageName
    if (Test-Path -LiteralPath $target) {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
    Expand-Archive -LiteralPath "$target.zip" -DestinationPath $target
}

Write-Information -InformationAction Continue -MessageData @"

The lab is ready. Content hash: $($package.ContentHash)

Sign in to $($machines.RUN) as $netBiosName\$adminName (Connect-LabVM -ComputerName $($machines.RUN)),
start PowerShell 7 as administrator, and run:

    Set-Location C:\Packages\$packageName
    .\Install-SqlServer.ps1 -WhatIf      # lists what would change
    .\Install-SqlServer.ps1              # installs; exit code 0
    .\Install-SqlServer.ps1              # second run: 0 step(s) changed

Forced reboot test: make a restart pending on $($machines.SQL), then run again. The Prerequisite step restarts the node and the run continues with the next step:

    Invoke-Command -ComputerName $($machines.SQL) -ScriptBlock { Set-Content -Path C:\Windows\Temp\reboot-test.txt -Value x; Set-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -Type MultiString -Value @('\??\C:\Windows\Temp\reboot-test.txt', '') }
    .\Install-SqlServer.ps1

Logs, checkpoints, and test results: C:\ProgramData\SqlInstallWizard\runs\Lab-Standalone-v1 on $($machines.RUN).
"@
