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
        Every environment and site profile also carries SettingCount and
        SettingSummary, one line with the label and value of each setting it
        sets, for the overview.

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
    # The overview shows what each profile sets in one line, in wizard step order.
    $catalog = @(Get-SqlWizardProfileSettingCatalog)
    foreach ($environmentProfile in Get-SqlWizardProfile @query) {
        foreach ($profileItem in @($environmentProfile) + @($environmentProfile.Sites | Where-Object -FilterScript { $null -ne $_ })) {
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
        $environmentProfile | Add-Member -NotePropertyName 'CanEdit' -NotePropertyValue ([bool]$editable[$environmentProfile.CustomerId]) -PassThru
    }
}