function Get-SqlWizardAppProfileLayer {
    <#
    .SYNOPSIS
        Returns the profile layers of a customer with their profiles, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Returns the layers each customer
        the caller has a role for defined, such as Environment, Application,
        or Site, in merge order (phase 2 plan P33). Each layer says whether
        the caller can change it (CanEdit: the customer's Admin role or the
        PSU role Administrator, plan P30); each profile adds SettingCount and
        SettingSummary, what it sets in one line in wizard step order.

    .PARAMETER CustomerId
        Returns only the layers of this customer.

    .EXAMPLE
        Get-SqlWizardAppProfileLayer -CustomerId $customer.Id

        Returns the customer's layers in merge order with their profiles.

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
    # The page shows what each profile sets in one line, in wizard step order.
    $catalog = @(Get-SqlWizardProfileSettingCatalog)
    foreach ($layer in Get-SqlWizardProfileLayer @query) {
        foreach ($profileItem in $layer.Profiles) {
            $summary = foreach ($setting in $catalog) {
                if ($profileItem.Settings.Contains($setting.Name)) {
                    "$($setting.Label): $(Format-SqlWizardProfileSettingValue -Value $profileItem.Settings[$setting.Name])"
                }
            }
            $profileItem | Add-Member -NotePropertyMembers ([ordered]@{
                    SettingCount   = $profileItem.Settings.Count
                    SettingSummary = (@($summary) -join " $([char]0x00B7) ")
                }) -Force
        }
        $layer | Add-Member -NotePropertyName 'CanEdit' -NotePropertyValue ([bool]$editable[$layer.CustomerId]) -PassThru
    }
}
