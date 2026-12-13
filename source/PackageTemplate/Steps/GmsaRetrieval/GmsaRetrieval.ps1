function Test-SqlStepGmsaRetrievalApplicable {
    <#
    .SYNOPSIS
        Applies when the engine or agent account is a gMSA.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepGmsaRetrievalApplicable -Context $Context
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

function Test-SqlStepGmsaRetrieval {
    <#
    .SYNOPSIS
        Tests that the node can retrieve the password of every gMSA.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepGmsaRetrieval -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    foreach ($name in Get-SqlInstallGmsaName -Context $Context) {
        if (-not (Test-SqlInstallGmsa -Context $Context -Name $name)) {
            return $false
        }
    }
    $true
}

function Set-SqlStepGmsaRetrieval {
    <#
    .SYNOPSIS
        Stops the run with the request for the AD team; this step changes nothing.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepGmsaRetrieval -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $missing = @(Get-SqlInstallGmsaName -Context $Context | Where-Object -FilterScript { -not (Test-SqlInstallGmsa -Context $Context -Name $_) })
    if ($PSCmdlet.ShouldProcess($Context.ComputerName, 'Report the gMSA the node cannot retrieve')) {
        throw "$($Context.ComputerName) cannot retrieve the password of $($missing -join ', '). Ask the AD team to add the computer account to PrincipalsAllowedToRetrieveManagedPassword, restart the node, and run the package again."
    }
    @{}
}
