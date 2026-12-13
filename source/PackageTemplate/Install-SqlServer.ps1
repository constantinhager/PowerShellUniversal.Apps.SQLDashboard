<#
.SYNOPSIS
    Installs SQL Server on the nodes of this package.

.DESCRIPTION
    Run this script on the run host, in PowerShell 7.4 or later, as an
    identity that is a local administrator on every node and a member of one
    of the sysadmin groups of the definition. The run host needs the modules
    of RequiredModules.psd1 (Pester in exactly its version, the others in at
    least theirs; the newest installed version is used), read access to the
    media share, WinRM to
    every node, and, when the definition references secrets,
    Microsoft.PowerShell.SecretManagement with a vault that holds them.

    The script checks the package against manifest.json, runs every step on
    every node, runs the end-state tests, and scans its logs for secrets. A
    second run changes nothing on installed nodes. A run that stopped
    resumes after the last completed step. Logs, checkpoints, and test
    results go to RunRoot; the logs are PSFramework JSON lines, one file
    per node and one per run, plus a transcript. Run-host settings such as
    SqlInstall.RunRoot can be changed with Set-PSFConfig and kept with
    Register-PSFConfig. The exit code is 0 on success and 1 on failure.

.PARAMETER ComputerName
    Runs only these nodes of the package.

.PARAMETER Credential
    WinRM credential for the nodes; the current identity when omitted.

.PARAMETER RunRoot
    Folder for logs, checkpoints, and test results. Defaults to
    <setting SqlInstall.RunRoot>\<DefinitionName>-v<Version>, by default below
    %ProgramData%\SqlInstallWizard\runs.

.PARAMETER ThrottleLimit
    Number of nodes that install at the same time. Defaults to the setting
    SqlInstall.ThrottleLimit, 8 unless the run host changed it.

.EXAMPLE
    .\Install-SqlServer.ps1 -WhatIf

    Tests every step and lists what the run would change.

.EXAMPLE
    .\Install-SqlServer.ps1

    Installs SQL Server on every node of the package.
#>
#Requires -Version 7.4
[CmdletBinding(SupportsShouldProcess)]
param (
    [Parameter()]
    [string[]]
    $ComputerName,

    [Parameter()]
    [pscredential]
    $Credential,

    [Parameter()]
    [string]
    $RunRoot,

    [Parameter()]
    [ValidateRange(1, 64)]
    [int]
    $ThrottleLimit
)

$ErrorActionPreference = 'Stop'
try {
    # The orchestrator module needs PSFramework at import; name every missing required module up front.
    $requiredModules = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath 'RequiredModules.psd1')
    $missingModules = foreach ($moduleName in $requiredModules.Keys) {
        $specification = $requiredModules[$moduleName]
        $installed = @(Get-Module -Name $moduleName -ListAvailable)
        if ($specification['RequiredVersion']) {
            if (-not ($installed | Where-Object -FilterScript { $_.Version -eq [version]$specification['RequiredVersion'] })) {
                "Install-PSResource -Name $moduleName -Version $($specification['RequiredVersion'])"
            }
        }
        elseif (-not ($installed | Where-Object -FilterScript { $_.Version -ge [version]$specification['MinimumVersion'] })) {
            "Install-PSResource -Name $moduleName"
        }
    }
    if ($missingModules) {
        throw "The run host misses required modules. Install them with: $($missingModules -join '; ')"
    }

    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'Modules\SqlInstall\SqlInstall.psd1') -Force

    $runParameters = @{ PackagePath = $PSScriptRoot; WhatIf = [bool]$WhatIfPreference }
    foreach ($name in 'ComputerName', 'Credential', 'RunRoot', 'ThrottleLimit') {
        if ($PSBoundParameters.ContainsKey($name)) {
            $runParameters[$name] = $PSBoundParameters[$name]
        }
    }

    $summary = Invoke-SqlInstall @runParameters
    $summary
    if ($summary.Status -ne 'Succeeded') {
        exit 1
    }
    exit 0
}
catch {
    Write-Error -ErrorRecord $_ -ErrorAction Continue
    exit 1
}
