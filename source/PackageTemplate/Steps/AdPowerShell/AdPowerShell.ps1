function Test-SqlStepAdPowerShellApplicable {
    <#
    .SYNOPSIS
        Applies when the engine or agent account is a gMSA.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAdPowerShellApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlInstallGmsaName -Context $Context).Count -gt 0
}

function Test-SqlStepAdPowerShell {
    <#
    .SYNOPSIS
        Tests that the Active Directory module is installed on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAdPowerShell -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    Get-SqlInstallWindowsFeature -Context $Context -Name 'RSAT-AD-PowerShell'
}

function Set-SqlStepAdPowerShell {
    <#
    .SYNOPSIS
        Installs the RSAT-AD-PowerShell feature on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepAdPowerShell -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, 'Install RSAT-AD-PowerShell')) {
        return @{}
    }
    $result = Install-SqlInstallWindowsFeature -Context $Context -Name 'RSAT-AD-PowerShell'
    @{ RebootRequired = [bool]$result.RebootRequired; Message = 'Installed RSAT-AD-PowerShell.' }
}
