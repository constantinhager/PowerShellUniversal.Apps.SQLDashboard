function Get-SqlWizardAppDefinition {
    <#
    .SYNOPSIS
        Returns the install definitions the signed-in PSU user may see.

    .DESCRIPTION
        Called from the app's pages; the user comes from the app's $User and
        $Roles, never from a parameter. Returns the install definitions of
        every customer the user holds a role for, or of all customers for an
        Administrator, with the latest version number and the user's
        permission. A definition of another customer is never returned, also
        not by its ID.

    .PARAMETER Id
        Returns only the definition with this ID, if the user may see it.

    .PARAMETER CustomerId
        Returns only the definitions of this customer.

    .EXAMPLE
        Get-SqlWizardAppDefinition

        Returns every definition the signed-in user may see.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $query = @{ Context = $context }
    foreach ($name in 'Id', 'CustomerId') {
        if ($PSBoundParameters.ContainsKey($name)) {
            $query[$name] = $PSBoundParameters[$name]
        }
    }
    Get-SqlWizardDefinition @query
}
