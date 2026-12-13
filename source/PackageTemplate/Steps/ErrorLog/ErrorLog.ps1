function Test-SqlStepErrorLogApplicable {
    <#
    .SYNOPSIS
        Applies when the number of error logs is set.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepErrorLogApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $null -ne $Context.Settings['errorLogCount']
}

function Test-SqlStepErrorLog {
    <#
    .SYNOPSIS
        Tests the number of error log files.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepErrorLog -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    [int](Get-DbaErrorLogConfig -SqlInstance (Connect-SqlInstallInstance -Context $Context) -EnableException).LogCount -eq [int]$Context.Settings['errorLogCount']
}

function Set-SqlStepErrorLog {
    <#
    .SYNOPSIS
        Sets the number of error log files.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepErrorLog -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if ($PSCmdlet.ShouldProcess($Context.SqlConnection, "Keep $($Context.Settings['errorLogCount']) error logs")) {
        $null = Set-DbaErrorLogConfig -SqlInstance (Connect-SqlInstallInstance -Context $Context) -LogCount ([int]$Context.Settings['errorLogCount']) -EnableException -Confirm:$false
    }
    @{}
}
