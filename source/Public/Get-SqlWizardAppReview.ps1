function Get-SqlWizardAppReview {
    <#
    .SYNOPSIS
        Returns the step 10 review of the signed-in user's draft.

    .DESCRIPTION
        Checks the user's draft of an install definition as a whole, the way
        saving a version does, and then checks the settings of every node after
        the baseline, environment, and site profiles are merged in, the way
        generating a package does. Returns the errors (Step, Field, Message),
        a list of policy checks with the result Passed, Warning, or Failed,
        the effective settings per node with the layer each value comes from,
        and the changes since the latest saved version. CanSave is true when
        the user has the Author permission, nothing is invalid, and something
        changed. Uses the signed-in PSU user and roles. Needs the Read
        permission on the definition's customer.

    .PARAMETER DefinitionId
        ID of the install definition to review.

    .EXAMPLE
        $review = Get-SqlWizardAppReview -DefinitionId $DefinitionId

        Returns the review that step 10 of the wizard shows.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardReview -Context $context -DefinitionId $DefinitionId
}
