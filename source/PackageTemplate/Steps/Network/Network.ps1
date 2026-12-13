function Get-SqlStepNetworkDifference {
    <#
    .SYNOPSIS
        Returns which network settings differ: Port, Firewall, or both.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepNetworkDifference -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $port = Get-SqlInstallTcpPort -Context $Context
    if (-not $port -or $port.TcpPort -ne [string]$Context.Settings['tcpPort'] -or $port.TcpDynamicPorts.Length -gt 0) {
        'Port'
    }

    if ($Context.Settings['openFirewall'] -eq $true) {
        $credential = Get-SqlInstallCredentialParameter -Context $Context
        $rules = @(Get-DbaFirewallRule -SqlInstance $Context.SqlInstance -Type Engine @credential -EnableException)
        if ($rules.Count -eq 0) {
            'Firewall'
        }
    }
}

function Test-SqlStepNetwork {
    <#
    .SYNOPSIS
        Tests the static TCP port and the firewall rule.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepNetwork -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepNetworkDifference -Context $Context).Count -eq 0
}

function Set-SqlStepNetwork {
    <#
    .SYNOPSIS
        Sets the static TCP port and creates the firewall rule.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepNetwork -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $difference = @(Get-SqlStepNetworkDifference -Context $Context)
    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $restart = $false

    if ('Port' -in $difference -and $PSCmdlet.ShouldProcess($Context.SqlInstance, "Set TCP port $($Context.Settings['tcpPort'])")) {
        $null = Set-DbaTcpPort -SqlInstance $Context.SqlInstance -Port ([int]$Context.Settings['tcpPort']) @credential -EnableException -Confirm:$false
        $restart = $true
    }
    if ('Firewall' -in $difference -and $PSCmdlet.ShouldProcess($Context.SqlInstance, 'Create the firewall rule')) {
        $null = New-DbaFirewallRule -SqlInstance $Context.SqlInstance -Type Engine @credential -EnableException -Confirm:$false
    }
    @{ RestartSqlService = $restart }
}
