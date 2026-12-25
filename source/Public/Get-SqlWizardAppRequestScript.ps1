function Get-SqlWizardAppRequestScript {
    <#
    .SYNOPSIS
        Returns Request-<Team>.ps1 with the open requests of a request's team and definition version.

    .DESCRIPTION
        Called from Download on Customer > Requests; the user comes from the
        app's $User and $Roles, never from a parameter. The script is the
        one the package carries, limited to the open requests the user sees;
        each request in it records the download in its timeline.

    .PARAMETER Id
        ID of the request the download starts from.

    .EXAMPLE
        Get-SqlWizardAppRequestScript -Id $request.Id

        Returns FileName Request-AD.ps1 and its Content.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardPrerequisiteRequestScript -Context $context -Id $Id
}
