function Set-SqlWizardAppCustomerStep {
    <#
    .SYNOPSIS
        Enables, deprecates, retires, or turns off a step for a customer, from the customer steps page.

    .DESCRIPTION
        Called from the app by a step maintainer of the customer or a PSU
        Administrator; the user comes from the app's $User and $Roles.
        Retired and Off are refused while the latest version of one of the
        customer's definitions uses the step.

    .PARAMETER CustomerId
        ID of the customer whose steps change.

    .PARAMETER StepVersionId
        ID of the step version, from Get-SqlWizardAppStepLibrary.

    .PARAMETER State
        Enabled, Deprecated, Retired, or Off.

    .EXAMPLE
        Set-SqlWizardAppCustomerStep -CustomerId $customer.Id -StepVersionId $step.Id -State Enabled

        Lets the customer's definitions choose the step.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $StepVersionId,

        [Parameter(Mandatory)]
        [ValidateSet('Enabled', 'Deprecated', 'Retired', 'Off')]
        [string]
        $State
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($StepVersionId, "Set the state $State for customer $CustomerId")) {
        return
    }
    Set-SqlWizardCustomerStep -Context $context -CustomerId $CustomerId -StepVersionId $StepVersionId -State $State -Confirm:$false
}
