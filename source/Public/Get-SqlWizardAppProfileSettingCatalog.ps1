function Get-SqlWizardAppProfileSettingCatalog {
    <#
    .SYNOPSIS
        Returns the settings a profile can hold, for the profiles pages.

    .DESCRIPTION
        Called from the profiles page and the baseline profile page to offer
        the settings in wizard step order, each with its label, the kind of
        input to show, and its fixed choices. Every signed-in user may read
        it; it holds no customer data.

    .EXAMPLE
        Get-SqlWizardAppProfileSettingCatalog | Where-Object -Property Step -EQ 6

        Returns the settings of wizard step 6.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    Get-SqlWizardProfileSettingCatalog
}