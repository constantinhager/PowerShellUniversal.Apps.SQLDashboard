<#
.SYNOPSIS
    Installs SQL Server on the nodes of this package.

.DESCRIPTION
    Run this script on the run host, in PowerShell 7.4 or later, as an
    identity that is a local administrator on every node and a member of one
    of the sysadmin groups of the definition. The run host needs the modules
    pinned in RequiredModules.psd1, read access to the media share, WinRM to
    every node, and, when the definition references secrets,
    Microsoft.PowerShell.SecretManagement with a vault that holds them.

    The script checks the package against manifest.json, runs every step on
    every node, runs the end-state tests, and scans its logs for secrets. A
    second run changes nothing on installed nodes. A run that stopped
    resumes after the last completed step. Logs, checkpoints, and test
    results go to RunRoot. The exit code is 0 on success and 1 on failure.

.PARAMETER ComputerName
    Runs only these nodes of the package.

.PARAMETER Credential
    WinRM credential for the nodes; the current identity when omitted.

.PARAMETER RunRoot
    Folder for logs, checkpoints, and test results. Defaults to
    %ProgramData%\SqlInstallWizard\runs\<DefinitionName>-v<Version>.

.PARAMETER ThrottleLimit
    Number of nodes that install at the same time.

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
    $ThrottleLimit = 8
)

$ErrorActionPreference = 'Stop'
try {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'Modules\SqlInstall\SqlInstall.psd1') -Force

    $runParameters = @{ PackagePath = $PSScriptRoot; ThrottleLimit = $ThrottleLimit; InformationAction = 'Continue'; WhatIf = [bool]$WhatIfPreference }
    foreach ($name in 'ComputerName', 'Credential', 'RunRoot') {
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
