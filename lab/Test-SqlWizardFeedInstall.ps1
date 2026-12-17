<#
    .SYNOPSIS
        Installs the app from the lab's file share feed and checks that install and removal change nothing else in PSU (N8).

    .DESCRIPTION
        Runs on the Hyper-V host. Copies the packed module (.nupkg) into the
        lab's file share feed \\SQLLabPSU1\PSRepo. Then, on the PSU host, it
        runs four phases, each with a PSU restart, because PSU picks up module
        changes only when it starts:

        1. Removes the app module and records a SHA-256 list of every file
           under PSU's Repository folder except the app's module folder.
        2. Installs the module from the feed with Save-PSResource into
           Repository\Modules, the folder Manage > Modules installs into, and
           records the list again.
        3. Removes the module and records the list a third time.
        4. Installs the module from the feed again, so the lab keeps the app.

        The check passes when the three lists are equal, the installed module
        holds .universal\ and lib\e_sqlite3.dll, and PSU answers on the app's
        URL only while the module is installed. The app's database and the
        customer roles it created stay, as the removal guide says. The script
        reports a table, writes it to a Markdown file when -ResultPath is
        given, and fails when a check fails.

        Pack the module first with .\build.ps1 -Tasks pack in its own process.
        The script must run elevated on the Hyper-V host, with AutomatedLab
        installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER PackagePath
        Path of the module's .nupkg. Defaults to the newest
        PowerShellUniversal.Apps.SQLDashboard.*.nupkg under output.

    .PARAMETER ResultPath
        Optional path of a Markdown file that receives the result.

    .EXAMPLE
        .\lab\Test-SqlWizardFeedInstall.ps1 -ResultPath .\output\N8-feed-install.md

        Installs and removes the newest packed module on SQLLabPSU1 and writes the result to output\N8-feed-install.md.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [string]
    $PackagePath,

    [Parameter()]
    [string]
    $ResultPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
if (-not $PackagePath) {
    $PackagePath = Get-ChildItem -Path (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'output') -Filter "$moduleName.*.nupkg" -File -Recurse -ErrorAction SilentlyContinue |
        Sort-Object -Property LastWriteTime -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $PackagePath) {
        throw 'No packed module found under output. Run .\build.ps1 -Tasks pack first.'
    }
}
$packageName = Split-Path -Path $PackagePath -Leaf
if ($packageName -notmatch "^$([regex]::Escape($moduleName))\.(?<Version>\d+\.\d+\.\d+)(-(?<Prerelease>[0-9A-Za-z]+))?\.nupkg$") {
    throw "$packageName is not a package of $moduleName."
}
$version = $Matches.Version
$prerelease = $Matches.Prerelease

# Runs on the PSU host in its own PowerShell 7 process, which has PSResourceGet, and writes one JSON document.
$phases = {
    param ([string] $ModuleName, [string] $Version, [string] $Prerelease)

    $ErrorActionPreference = 'Stop'
    $repository = 'C:\ProgramData\UniversalAutomation\Repository'
    $moduleRoot = Join-Path -Path $repository -ChildPath "Modules\$ModuleName"
    $feedName = 'SqlWizardLabFeed'
    $feedPath = 'C:\Shares\PSRepo'

    $stopUniversal = {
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
    }
    $startUniversal = {
        Start-Service -Name PowerShellUniversal
        $deadline = (Get-Date).AddMinutes(3)
        while (-not (Test-NetConnection -ComputerName localhost -Port 5000 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
            if ((Get-Date) -gt $deadline) {
                throw 'PowerShell Universal did not listen on port 5000 within 3 minutes of the start.'
            }
            Start-Sleep -Seconds 5
        }
        # PSU reads the module configuration after it starts listening.
        Start-Sleep -Seconds 30
    }
    $getFileList = {
        $prefix = $repository.TrimEnd('\') + '\'
        Get-ChildItem -LiteralPath $repository -Recurse -File -Force |
            Where-Object -FilterScript { -not $_.FullName.StartsWith($moduleRoot + '\', [System.StringComparison]::OrdinalIgnoreCase) } |
            ForEach-Object -Process { '{0} {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash, $_.FullName.Substring($prefix.Length) } |
            Sort-Object
    }
    $getAppStatus = {
        # HttpClient reports a redirect as it is; Invoke-WebRequest throws on one.
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.UseDefaultCredentials = $true
        $client = [System.Net.Http.HttpClient]::new($handler)
        try {
            $client.Timeout = [timespan]::FromSeconds(60)
            [int]$client.GetAsync('http://localhost:5000/sql-install-wizard').GetAwaiter().GetResult().StatusCode
        }
        finally {
            $client.Dispose()
        }
    }
    $installFromFeed = {
        if (-not (Get-PSResourceRepository -Name $feedName -ErrorAction SilentlyContinue)) {
            Register-PSResourceRepository -Name $feedName -Uri $feedPath -Trusted
        }
        $saveParameters = @{
            Name                = $ModuleName
            Version             = if ($Prerelease) { "$Version-$Prerelease" } else { $Version }
            Repository          = $feedName
            Path                = Join-Path -Path $repository -ChildPath 'Modules'
            TrustRepository     = $true
            SkipDependencyCheck = $true
        }
        if ($Prerelease) {
            $saveParameters.Prerelease = $true
        }
        Save-PSResource @saveParameters
    }
    $removeModule = {
        if (Test-Path -LiteralPath $moduleRoot) {
            Remove-Item -LiteralPath $moduleRoot -Recurse -Force
        }
    }

    & $stopUniversal
    & $removeModule
    & $startUniversal
    $before = @(& $getFileList)
    $statusBefore = & $getAppStatus

    & $stopUniversal
    & $installFromFeed
    $installedFolder = Join-Path -Path $moduleRoot -ChildPath $Version
    $installedFiles = [pscustomobject]@{
        Universal = Test-Path -LiteralPath (Join-Path -Path $installedFolder -ChildPath '.universal\schedules.ps1')
        Sqlite    = Test-Path -LiteralPath (Join-Path -Path $installedFolder -ChildPath 'lib\e_sqlite3.dll')
    }
    & $startUniversal
    $installed = @(& $getFileList)
    $statusInstalled = & $getAppStatus

    & $stopUniversal
    & $removeModule
    & $startUniversal
    $removed = @(& $getFileList)
    $statusRemoved = & $getAppStatus

    & $stopUniversal
    & $installFromFeed
    & $startUniversal
    $statusFinal = & $getAppStatus

    [pscustomobject]@{
        FileCount            = $before.Count
        ChangedByInstall     = @(Compare-Object -ReferenceObject $before -DifferenceObject $installed | ForEach-Object -Process { "$($_.SideIndicator) $($_.InputObject)" })
        ChangedByRemoval     = @(Compare-Object -ReferenceObject $before -DifferenceObject $removed | ForEach-Object -Process { "$($_.SideIndicator) $($_.InputObject)" })
        UniversalFolder      = $installedFiles.Universal
        SqliteLibrary        = $installedFiles.Sqlite
        StatusWithoutModule  = $statusBefore
        StatusInstalled      = $statusInstalled
        StatusAfterRemoval   = $statusRemoved
        StatusReinstalled    = $statusFinal
    } | ConvertTo-Json -Depth 4 -Compress
}

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there."
}
Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue
$psuHost = Get-LabVM | Where-Object -FilterScript { $_.Name -like '*PSU1' } | Select-Object -First 1 -ExpandProperty Name
if (-not $psuHost) {
    throw "Lab $LabName has no PSU host."
}

Write-Information -MessageData "Publishing $packageName to the file share feed of $psuHost." -InformationAction Continue
Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Remove the package from the feed' -NoDisplay -ArgumentList $packageName -ScriptBlock {
    param ($PackageName)
    Remove-Item -LiteralPath (Join-Path -Path 'C:\Shares\PSRepo' -ChildPath $PackageName) -Force -ErrorAction SilentlyContinue
}
Copy-LabFileItem -Path $PackagePath -ComputerName $psuHost -DestinationFolderPath 'C:\Shares\PSRepo'

Write-Information -MessageData "Installing and removing $moduleName $version on $psuHost; PSU restarts four times." -InformationAction Continue
$output = Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Install and remove the app' -PassThru -NoDisplay -ArgumentList $phases.ToString(), $moduleName, $version, ([string]$prerelease) -ScriptBlock {
    param ($Script, $ModuleName, $Version, $Prerelease)
    $scriptPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sqlwizard-feed-$([guid]::NewGuid().ToString('N')).ps1"
    Set-Content -LiteralPath $scriptPath -Value "param ([string] `$ModuleName, [string] `$Version, [string] `$Prerelease)`n& {`n$Script`n} -ModuleName `$ModuleName -Version `$Version -Prerelease `$Prerelease" -Encoding UTF8
    try {
        & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -File $scriptPath -ModuleName $ModuleName -Version $Version -Prerelease $Prerelease 2>&1 | ForEach-Object -Process { "$_" }
    }
    finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

$json = @($output) | Where-Object -FilterScript { $_ -like '{*' } | Select-Object -Last 1
if (-not $json) {
    throw "The install run on $psuHost returned no result:`n$(@($output) -join "`n")"
}
$result = $json | ConvertFrom-Json

$checks = @(
    [pscustomobject]@{ Check = 'Install changes no other file in Repository'; Passed = @($result.ChangedByInstall).Count -eq 0; Detail = "$($result.FileCount) files compared; $(@($result.ChangedByInstall).Count) differ" }
    [pscustomobject]@{ Check = 'Removal changes no other file in Repository'; Passed = @($result.ChangedByRemoval).Count -eq 0; Detail = "$(@($result.ChangedByRemoval).Count) differ" }
    [pscustomobject]@{ Check = 'The installed module holds .universal and the SQLite library'; Passed = $result.UniversalFolder -and $result.SqliteLibrary; Detail = ".universal: $($result.UniversalFolder), e_sqlite3.dll: $($result.SqliteLibrary)" }
    [pscustomobject]@{ Check = 'PSU serves the app only while the module is installed'; Passed = $result.StatusInstalled -ne $result.StatusWithoutModule -and $result.StatusAfterRemoval -eq $result.StatusWithoutModule -and $result.StatusReinstalled -eq $result.StatusInstalled; Detail = "HTTP without module $($result.StatusWithoutModule), installed $($result.StatusInstalled), removed $($result.StatusAfterRemoval), reinstalled $($result.StatusReinstalled)" }
)

$lines = @(
    '# Install from the file share feed and coexistence (N8)'
    ''
    "Checked $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $psuHost with $packageName from the file share feed."
    ''
    '| Check | Passed | Detail |'
    '| --- | --- | --- |'
)
foreach ($check in $checks) {
    $lines += "| $($check.Check) | $(if ($check.Passed) { 'Yes' } else { 'No' }) | $($check.Detail) |"
}
foreach ($difference in @($result.ChangedByInstall) + @($result.ChangedByRemoval)) {
    $lines += ''
    $lines += "- $difference"
}
$lines | Write-Output

if ($ResultPath) {
    $parent = Split-Path -Path $ResultPath -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        $null = New-Item -Path $parent -ItemType Directory -Force
    }
    Set-Content -LiteralPath $ResultPath -Value $lines -Encoding utf8
}

$failed = @($checks | Where-Object -FilterScript { -not $_.Passed })
if ($failed) {
    throw "The feed install check failed: $(@($failed.Check) -join '; ')."
}
