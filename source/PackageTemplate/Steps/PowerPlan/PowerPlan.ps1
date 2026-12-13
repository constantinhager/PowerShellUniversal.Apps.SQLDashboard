function Test-SqlStepPowerPlan {
    <#
    .SYNOPSIS
        Tests that the node uses the recommended power plan.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepPowerPlan -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    [bool](Test-DbaPowerPlan -ComputerName $Context.ComputerName @credential -EnableException).IsBestPractice
}

function Set-SqlStepPowerPlan {
    <#
    .SYNOPSIS
        Sets the High performance power plan on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepPowerPlan -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if ($PSCmdlet.ShouldProcess($Context.ComputerName, 'Set the power plan')) {
        $credential = Get-SqlInstallCredentialParameter -Context $Context
        $null = Set-DbaPowerPlan -ComputerName $Context.ComputerName @credential -EnableException -Confirm:$false
    }
    @{}
}
