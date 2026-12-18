function Get-SqlWizardAppProfile {
    <#
    .SYNOPSIS
        Returns the environment and site profiles the signed-in user may see, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Returns the environment profiles
        of the user's customers, each with its site profiles and CanEdit:
        whether the user may change it, which needs the customer's Admin
        role or the PSU role Administrator (plan P30). Readers and Authors
        see the profiles of their customers; nobody sees another customer's.

    .PARAMETER CustomerId
        Returns only the profiles of this customer.

    .EXAMPLE
        Get-SqlWizardAppProfile -CustomerId $customer.Id

        Returns the environment profiles of the customer with their sites.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $editable = @{}
    foreach ($customer in Get-SqlWizardCustomer -Context $context) {
        $editable[$customer.Id] = [bool]$customer.CanAdminister
    }

    $query = @{ Context = $context }
    if ($CustomerId) {
        $query['CustomerId'] = $CustomerId
    }
    foreach ($environmentProfile in Get-SqlWizardProfile @query) {
        $environmentProfile | Add-Member -NotePropertyName 'CanEdit' -NotePropertyValue ([bool]$editable[$environmentProfile.CustomerId]) -PassThru
    }
}