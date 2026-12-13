function Test-SqlStepServiceRestart {
    <#
    .SYNOPSIS
        Tests that no earlier step asked for a service restart.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepServiceRestart -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    -not [bool]$Context.State.RestartSqlService
}

function Set-SqlStepServiceRestart {
    <#
    .SYNOPSIS
        Restarts the engine and, except for Express, the agent service.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepServiceRestart -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $PSCmdlet.ShouldProcess($Context.SqlInstance, 'Restart the SQL Server services')) {
        return @{}
    }
    $serviceType = if ($Context.Settings['edition'] -ceq 'Express') { @('Engine') } else { @('Engine', 'Agent') }
    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $null = Restart-DbaService -SqlInstance $Context.SqlInstance -Type $serviceType @credential -Force -EnableException -Confirm:$false
    $Context.State.RestartSqlService = $false
    @{ Message = "Restarted $($serviceType -join ' and ')." }
}
