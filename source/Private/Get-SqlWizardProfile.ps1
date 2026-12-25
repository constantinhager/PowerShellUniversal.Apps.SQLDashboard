function Get-SqlWizardProfile {
    <#
    .SYNOPSIS
        Returns the profiles of the caller's customers.

    .DESCRIPTION
        Returns every profile of every layer of the customers the caller has a
        role for (phase 2 plan P33), each with its layer, its customer, its
        settings as a hashtable, and the number of definitions that chose it.
        Nobody sees another customer's profiles. Get-SqlWizardProfileLayer
        returns the same profiles grouped by layer.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Returns only the profiles of this customer.

    .PARAMETER Id
        Returns only this profile.

    .EXAMPLE
        Get-SqlWizardProfile -Context $context -Id $profileId

        Returns the profile, or nothing when it does not exist or belongs to a
        customer the caller has no role for.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter()]
        [string]
        $CustomerId,

        [Parameter()]
        [string]
        $Id
    )

    $query = @{ Context = $Context }
    if ($CustomerId) {
        $query['CustomerId'] = $CustomerId
    }
    if ($Id) {
        $query['ProfileId'] = $Id
    }
    foreach ($layer in Get-SqlWizardProfileLayer @query) {
        foreach ($profileItem in $layer.Profiles) {
            if (-not $Id -or $profileItem.Id -eq $Id) {
                $profileItem
            }
        }
    }
}
