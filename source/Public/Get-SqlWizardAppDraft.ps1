function Get-SqlWizardAppDraft {
    <#
    .SYNOPSIS
        Returns the wizard state of an install definition for the signed-in user.

    .DESCRIPTION
        Called from the wizard page; the user comes from the app's $User and
        $Roles, never from a parameter. Returns the user's own draft of the
        definition: topology, SQL Server version, nodes, the other answers,
        and the wizard step the user reached. Without a draft, the state
        starts from the latest saved version, or from defaults for a new
        definition (Standalone, the Engine feature, the default instance).
        Also returns the definition and the user's permission on it, Read or
        Author. A definition the user cannot access is reported as not found.

    .PARAMETER DefinitionId
        ID of the install definition.

    .EXAMPLE
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId

        Returns the state the wizard page renders, for example $state.CurrentStep.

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
    Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
}
