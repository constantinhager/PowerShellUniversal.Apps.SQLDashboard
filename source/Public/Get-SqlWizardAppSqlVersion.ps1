function Get-SqlWizardAppSqlVersion {
    <#
    .SYNOPSIS
        Returns the SQL Server versions the wizard offers today, for step 2 and the versions admin page.

    .DESCRIPTION
        Called from the wizard page and the SQL Server versions admin page;
        the user comes from the app's $User and $Roles. Returns the versions
        that are still in extended support and that dbatools can install,
        each with its end of extended support, the days left, and a warning
        flag for versions within 12 months of that day. With
        -IncludeUnavailable it also returns the versions step 2 hides. The
        lifecycle data belongs to no customer, but the user must be signed in.

    .PARAMETER IncludeUnavailable
        Also returns the versions past their end of extended support or
        without dbatools support, for the admin page.

    .EXAMPLE
        Get-SqlWizardAppSqlVersion | Where-Object EndOfSupportWarning

        Lists the offered versions that leave extended support within 12 months.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [switch]
        $IncludeUnavailable
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardSqlVersion -Context $context -IncludeUnavailable:$IncludeUnavailable
}
