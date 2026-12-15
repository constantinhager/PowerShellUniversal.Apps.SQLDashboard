<#
    .SYNOPSIS
        Lets the PowerShell Universal host of the lab read node facts on the SQL nodes.

    .DESCRIPTION
        The wizard's Look up buttons query memory, cores, volumes, and their
        allocation unit over WinRM and WMI. They run as the PSU service
        account; as LocalSystem, PSU reaches a node as the computer account of
        SQLLabPSU1. That account has no rights on the nodes, so the lookup
        fails with Access is denied.

        This script grants the computer account read access on every SQL node
        of the lab, and nothing more: membership in the local group Remote
        Management Users (WinRM) and the WMI rights Enable account and Remote
        enable on the namespace root\cimv2. It changes no other permission.
        With -Revoke it removes both again. Run it elevated on the Hyper-V
        host in a new PowerShell 7 window, with AutomatedLab installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER Revoke
        Removes the group membership and the WMI rights again.

    .EXAMPLE
        .\lab\Grant-SqlWizardNodeLookup.ps1

        Grants SQLWIZARD\SQLLabPSU1$ read access on SQLLabSQL1 and SQLLabSQL2.

    .EXAMPLE
        .\lab\Grant-SqlWizardNodeLookup.ps1 -Revoke

        Removes that access again.
#>
[CmdletBinding(SupportsShouldProcess)]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [switch]
    $Revoke
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there."
}
Import-Lab -Name $LabName -NoValidation

$lab = Get-Lab
$domainNetBios = ($lab.Domains[0].Name -split '\.')[0].ToUpperInvariant()
$psuHost = (Get-LabVM | Where-Object -FilterScript { $_.Name -like '*PSU1' }).Name
$sqlNodes = @((Get-LabVM | Where-Object -FilterScript { $_.Name -like '*SQL[0-9]*' }).Name)
if (-not $psuHost -or $sqlNodes.Count -eq 0) {
    throw "Lab '$LabName' has no PSU host or no SQL nodes."
}
$account = "$domainNetBios\$psuHost`$"
$action = if ($Revoke) { 'Revoke node lookup rights' } else { 'Grant node lookup rights' }

if (-not $PSCmdlet.ShouldProcess(($sqlNodes -join ', '), "$action for $account")) {
    return
}

# Invoke-LabCommand runs Windows PowerShell 5.1 on the nodes.
Invoke-LabCommand -ComputerName $sqlNodes -ActivityName "$action for $account" -PassThru -ArgumentList $account, ([bool]$Revoke) -ScriptBlock {
    param ($Account, $Revoke)

    $sid = ([System.Security.Principal.NTAccount]$Account).Translate([System.Security.Principal.SecurityIdentifier]).Value
    $groupMember = Get-LocalGroupMember -SID 'S-1-5-32-580' | Where-Object -FilterScript { $_.SID.Value -eq $sid }
    if ($Revoke -and $groupMember) {
        Remove-LocalGroupMember -SID 'S-1-5-32-580' -Member $sid
    }
    elseif (-not $Revoke -and -not $groupMember) {
        Add-LocalGroupMember -SID 'S-1-5-32-580' -Member $sid
    }

    $getSddl = {
        $binary = (Invoke-CimMethod -Namespace 'root/cimv2' -ClassName '__SystemSecurity' -MethodName 'GetSD').SD
        (Invoke-CimMethod -ClassName 'Win32_SecurityDescriptorHelper' -MethodName 'BinarySDToSDDL' -Arguments @{ BinarySD = $binary }).SDDL
    }

    # WMI rights: CC = Enable account (0x1), WP = Remote enable (0x20); CI applies them to child namespaces.
    $ace = "(A;CI;CCWP;;;$sid)"
    $sddl = & $getSddl
    $hasAce = $sddl.Contains($ace)
    $newSddl = $null
    if ($Revoke -and $hasAce) {
        $newSddl = $sddl.Replace($ace, '')
    }
    elseif (-not $Revoke -and -not $hasAce) {
        $saclStart = $sddl.IndexOf('S:')
        $newSddl = if ($saclStart -ge 0) { $sddl.Insert($saclStart, $ace) } else { $sddl + $ace }
    }
    if ($newSddl) {
        $newBinary = (Invoke-CimMethod -ClassName 'Win32_SecurityDescriptorHelper' -MethodName 'SDDLToBinarySD' -Arguments @{ SDDL = $newSddl }).BinarySD
        $null = Invoke-CimMethod -Namespace 'root/cimv2' -ClassName '__SystemSecurity' -MethodName 'SetSD' -Arguments @{ SD = $newBinary }
    }

    [pscustomobject]@{
        Node                   = $env:COMPUTERNAME
        RemoteManagementUsers  = [bool](Get-LocalGroupMember -SID 'S-1-5-32-580' | Where-Object -FilterScript { $_.SID.Value -eq $sid })
        WmiRemoteEnableOnCimV2 = (& $getSddl).Contains($ace)
    }
}
