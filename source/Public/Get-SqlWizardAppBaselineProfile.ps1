function Get-SqlWizardAppBaselineProfile {
    <#
    .SYNOPSIS
        Returns the global baseline profile, for the baseline profile page.

    .DESCRIPTION
        Called from Administration > Baseline profile and from the profiles
        page, which shows the baseline values a profile overrides. Returns
        the baseline's settings and who changed them last. Every signed-in
        user may read it; only a PSU Administrator may change it.

    .EXAMPLE
        (Get-SqlWizardAppBaselineProfile).Settings['tcpPort']

        Returns the TCP port of the baseline, if it sets one.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardBaselineProfile -Context $context
}