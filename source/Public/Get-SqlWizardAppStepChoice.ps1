function Get-SqlWizardAppStepChoice {
    <#
    .SYNOPSIS
        Lists the steps wizard step 9 shows for the signed-in user's draft.

    .DESCRIPTION
        Returns the built-in steps for orientation and the custom steps the
        draft of an install definition may run, in run order, as
        Get-SqlWizardStepChoice gives them for the draft's customer, topology,
        and chosen steps (phase 2 plan P38 to P40). Uses the signed-in PSU
        user and roles; needs the Read permission on the definition's customer.

    .PARAMETER DefinitionId
        ID of the install definition whose draft step 9 shows.

    .EXAMPLE
        $choices = Get-SqlWizardAppStepChoice -DefinitionId $DefinitionId

        Returns the steps step 9 of the wizard lists.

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
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    Get-SqlWizardStepChoice -Context $context -CustomerId $state.Definition.CustomerId -Topology $state.Topology -Selected @($state.CustomSteps) -ExecutionMode (Get-SqlWizardExecutionMode -Layers $state.Layers)
}