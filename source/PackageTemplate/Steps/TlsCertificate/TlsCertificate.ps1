function Test-SqlStepTlsCertificateApplicable {
    <#
    .SYNOPSIS
        Applies when a TLS certificate thumbprint is set.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepTlsCertificateApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    -not [string]::IsNullOrEmpty([string]$Context.Settings['tlsThumbprint'])
}

function Test-SqlStepTlsCertificate {
    <#
    .SYNOPSIS
        Tests that the instance uses the certificate with the configured thumbprint.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepTlsCertificate -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $certificate = Get-DbaNetworkCertificate -SqlInstance $Context.SqlInstance @credential -EnableException
    [string]$certificate.Thumbprint -eq [string]$Context.Settings['tlsThumbprint']
}

function Set-SqlStepTlsCertificate {
    <#
    .SYNOPSIS
        Binds the certificate to the instance and restarts the engine.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepTlsCertificate -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $PSCmdlet.ShouldProcess($Context.SqlInstance, 'Set the TLS certificate')) {
        return @{}
    }
    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $null = Set-DbaNetworkCertificate -SqlInstance $Context.SqlInstance -Thumbprint ([string]$Context.Settings['tlsThumbprint']) @credential -EnableException -Confirm:$false
    # The later steps validate this certificate, so it must take effect now, not at the end of the run.
    $null = Restart-DbaService -SqlInstance $Context.SqlInstance -Type Engine @credential -Force -EnableException -Confirm:$false
    @{}
}
