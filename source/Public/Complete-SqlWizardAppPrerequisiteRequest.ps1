function Complete-SqlWizardAppPrerequisiteRequest {
    <#
    .SYNOPSIS
        Marks a prerequisite request done for the signed-in user.

    .DESCRIPTION
        Called from Mark done on Customer > Requests; the user comes from the
        app's $User and $Roles, never from a parameter. A member of the
        request's team, the customer's Admin, or an Administrator sets an
        open request Attested, with an optional note in the timeline (phase
        2 plan P50).

    .PARAMETER Id
        ID of the prerequisite request to mark done.

    .PARAMETER Note
        Optional note for the timeline, at most 500 characters.

    .EXAMPLE
        Complete-SqlWizardAppPrerequisiteRequest -Id $request.Id -Note 'Done, change CHG-4711.' -Confirm:$false

        Sets the request Attested and returns it.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter()]
        [AllowEmptyString()]
        [string]
        $Note = ''
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("request $Id", 'Mark done')) {
        return
    }
    Complete-SqlWizardPrerequisiteRequest -Context $context -Id $Id -Note $Note -Confirm:$false
}
