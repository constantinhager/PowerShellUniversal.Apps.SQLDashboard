function Get-SqlWizardAppSqlVersion {
    <#
    .SYNOPSIS
        Returns the SQL Server versions the wizard offers today, for step 2.

    .DESCRIPTION
        Called from the wizard page; the user comes from the app's $User and
        $Roles. Returns the versions that are still in extended support and
        that dbatools can install, each with its end of extended support, the
        days left, and a warning flag for versions within 12 months of that
        day. The lifecycle data belongs to no customer, but the user must be
        signed in.

    .EXAMPLE
        Get-SqlWizardAppSqlVersion | Where-Object EndOfSupportWarning

        Lists the offered versions that leave extended support within 12 months.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardSqlVersion -Context $context
}
