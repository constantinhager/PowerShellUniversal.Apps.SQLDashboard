function Get-SqlWizardAppCustomerSoftware {
    <#
    .SYNOPSIS
        Returns the software values of the customers, for both Software pages and step 8.

    .DESCRIPTION
        Called from the app by a signed-in user; the user comes from the
        app's $User and $Roles. Returns, for each customer the user has a role
        for, who manages its software, the SSMS version it requires (its own
        or the global one), its layout share, the community tool archives its
        packages carry (its own or the MSP's), and CanEdit, whether the user
        may change them (see Get-SqlWizardCustomerSoftware). A customer the
        user has no role for is not returned, like an unknown ID.

    .PARAMETER CustomerId
        Only this customer; nothing for a customer without a role, as for an unknown ID.

    .PARAMETER CheckGitHub
        Compares each archive with the newest version of the tool on GitHub,
        asked from the PSU host (cached for an hour).

    .PARAMETER IncludeInventory
        Adds Inventory: how many nodes of the customer have an inventory, how
        many are current, and how many need attention.

    .PARAMETER SkipArchives
        Leaves the archives out, which reads no files; for the menu and the
        pages that need the versions only.

    .EXAMPLE
        Get-SqlWizardAppCustomerSoftware -CustomerId $customer.Id -CheckGitHub

        Returns the software of one customer with the GitHub state of its archives.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [string]
        $CustomerId,

        [Parameter()]
        [switch]
        $CheckGitHub,

        [Parameter()]
        [switch]
        $IncludeInventory,

        [Parameter()]
        [switch]
        $SkipArchives
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $parameters = @{ Context = $context; SkipArchives = $SkipArchives }
    if ($PSBoundParameters.ContainsKey('CustomerId')) {
        $parameters['CustomerId'] = $CustomerId
    }
    $softwareList = @(Get-SqlWizardCustomerSoftware @parameters)
    $nodes = if ($IncludeInventory -and $softwareList.Count -gt 0) {
        $inventoryParameters = @{ Context = $context }
        if ($PSBoundParameters.ContainsKey('CustomerId')) {
            $inventoryParameters['CustomerId'] = $CustomerId
        }
        @(Get-SqlWizardNodeInventory @inventoryParameters)
    }
    foreach ($software in $softwareList) {
        if ($CheckGitHub -and -not $SkipArchives) {
            $software.Archives = @($software.Archives | Add-SqlWizardToolGitHubStatus)
        }
        if ($IncludeInventory) {
            $customerNodes = @($nodes | Where-Object -Property CustomerId -EQ $software.CustomerId)
            $software | Add-Member -NotePropertyName 'Inventory' -NotePropertyValue ([pscustomobject]@{
                    Total          = $customerNodes.Count
                    Current        = @($customerNodes | Where-Object -FilterScript { $_.SsmsFlag -eq 'Current' -and -not $_.NeedsAttention }).Count
                    NeedsAttention = @($customerNodes | Where-Object -Property NeedsAttention).Count
                })
        }
        $software
    }
}
