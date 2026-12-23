function Get-SqlWizardAppStepLibrary {
    <#
    .SYNOPSIS
        Lists the imported step modules, for the step library and customer steps pages.

    .DESCRIPTION
        Called from the app by a signed-in user; the user comes from the
        app's $User and $Roles. Without -CustomerId it returns the whole
        library with the customers each step is enabled for, for a PSU
        Administrator. With -CustomerId it adds the customer's state of each
        step and the definitions that use it, for anyone who may read the
        customer.

    .PARAMETER CustomerId
        Adds the state of every step for this customer.

    .EXAMPLE
        Get-SqlWizardAppStepLibrary -CustomerId $customer.Id

        Lists the library with the customer's state of each step.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardStepLibrary -Context $context @PSBoundParameters
}
