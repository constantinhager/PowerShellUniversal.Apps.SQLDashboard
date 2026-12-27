function Get-SqlWizardAppVerification {
    <#
    .SYNOPSIS
        Returns the verification channel of an install definition for the signed-in user.

    .DESCRIPTION
        Called by the card Requests for owner teams in step 10 (phase 2
        WP16 slice 3); the user comes from the app's $User and $Roles,
        never from a parameter. Returns the channel of the latest saved
        version, the profile that sets it, the last direct check, and the
        next run of the schedule. A definition the user cannot read is
        reported as not found.

    .PARAMETER DefinitionId
        ID of the install definition whose channel is shown.

    .EXAMPLE
        Get-SqlWizardAppVerification -DefinitionId $definition.Id

        Returns Channel, ProfileName, LastRunAt, LastRunBy, and NextRunAt.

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
    Get-SqlWizardVerification -Context $context -DefinitionId $DefinitionId
}
