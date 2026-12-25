function Get-SqlWizardAppPrerequisiteRequest {
    <#
    .SYNOPSIS
        Returns the prerequisite requests of a customer that the signed-in user sees.

    .DESCRIPTION
        Called from Customer > Requests; the user comes from the app's $User
        and $Roles, never from a parameter. A customer role or Administrator
        shows every team's requests, an owner team role only the team's
        (phase 2 plan P22). Each request has its timeline and CanMarkDone.

    .PARAMETER CustomerId
        ID of the customer whose requests are listed.

    .PARAMETER Status
        Open, Done, Cancelled, or All (default).

    .PARAMETER DefinitionVersionId
        Only the requests carried by this definition version, for step 10.

    .EXAMPLE
        Get-SqlWizardAppPrerequisiteRequest -CustomerId $customer.Id -Status Open

        Returns the open requests of the customer that the user sees.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter()]
        [ValidateSet('Open', 'Done', 'Cancelled', 'All')]
        [string]
        $Status = 'All',

        [Parameter()]
        [string]
        $DefinitionVersionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardPrerequisiteRequest -Context $context -CustomerId $CustomerId -Status $Status -DefinitionVersionId $DefinitionVersionId
}
