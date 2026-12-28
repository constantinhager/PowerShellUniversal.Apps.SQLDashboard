function Set-SqlWizardAppSsmsVersion {
    <#
    .SYNOPSIS
        Sets the required SSMS version, from the Software page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Sets the SSMS version that packages generated
        from now on install and report against: a typed version, or with
        -UseLatest the current version of Microsoft's release channel, asked
        from the PSU host. Packages generated earlier keep their version.
        The layouts on the customers' media shares must then be refreshed to
        that version, or the install stops before setup.

        With -CustomerId the version becomes that customer's own (plan P26):
        its packages require it, and its inventory compares with it at once;
        -FollowGlobal clears it again. The editor of the customer's software
        sets it: a PSU Administrator for a customer the MSP manages, the
        customer's Admin role for a customer that manages its software.

    .PARAMETER Version
        Required version as Microsoft displays it, for example 22.13.2.

    .PARAMETER UseLatest
        Takes the current version of the SSMS 22 release channel.

    .PARAMETER CustomerId
        Sets the customer's own required version instead of the global one.

    .PARAMETER FollowGlobal
        Clears the customer's own version, so the global version applies to
        the customer again; needs -CustomerId.

    .EXAMPLE
        Set-SqlWizardAppSsmsVersion -UseLatest

        Requires the current SSMS version.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Version')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory, ParameterSetName = 'Version')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Version,

        [Parameter(Mandatory, ParameterSetName = 'Latest')]
        [switch]
        $UseLatest,

        [Parameter(ParameterSetName = 'Version')]
        [Parameter(ParameterSetName = 'Latest')]
        [Parameter(Mandatory, ParameterSetName = 'Global')]
        [string]
        $CustomerId,

        [Parameter(Mandatory, ParameterSetName = 'Global')]
        [switch]
        $FollowGlobal
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if ($CustomerId) {
        $software = Assert-SqlWizardSoftwareEditor -Context $context -CustomerId $CustomerId -SkipArchives
        if ($UseLatest) {
            $latest = Get-SqlWizardSsmsLatest -Force
            if ($latest.Error) {
                throw [System.InvalidOperationException]::new("$($latest.Error) Type the version instead.")
            }
            $Version = $latest.Version
        }
        $target = if ($FollowGlobal) { '' } else { $Version }
        if (-not $PSCmdlet.ShouldProcess($software.CustomerName, $(if ($FollowGlobal) { 'Follow the global SSMS version' } else { "Require SSMS $Version" }))) {
            return
        }
        return (Set-SqlWizardCustomerSsmsVersion -Context $context -Id $CustomerId -Version $target -Confirm:$false)
    }
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the required SSMS version.')
    }
    if ($UseLatest) {
        $latest = Get-SqlWizardSsmsLatest -Force
        if ($latest.Error) {
            throw [System.InvalidOperationException]::new("$($latest.Error) Type the version instead.")
        }
        $Version = $latest.Version
    }
    if (-not $PSCmdlet.ShouldProcess('SSMS', "Require version $Version")) {
        return
    }
    Set-SqlWizardSoftwareRequirement -Context $context -Name 'SSMS' -Version $Version -Confirm:$false
}
