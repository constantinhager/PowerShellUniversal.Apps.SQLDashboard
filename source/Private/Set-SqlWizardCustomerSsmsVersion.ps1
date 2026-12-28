function Set-SqlWizardCustomerSsmsVersion {
    <#
    .SYNOPSIS
        Sets or clears the SSMS version a customer requires.

    .DESCRIPTION
        Stores the customer's own required SSMS version (plan P26) with the
        time and the user, or clears it so the customer follows the global
        version again. Packages generated afterwards for the customer require
        it, and the inventory compares the customer's nodes with it at once.
        Only the editor of the customer's software may set it (see
        Assert-SqlWizardSoftwareEditor).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; must be allowed to edit
        the customer's software.

    .PARAMETER Id
        ID of the customer whose required SSMS version changes.

    .PARAMETER Version
        Required version such as 22.14.0; empty clears the customer's own
        version, so the global version applies again.

    .EXAMPLE
        Set-SqlWizardCustomerSsmsVersion -Context $context -Id $customer.Id -Version '22.14.0'

        Requires SSMS 22.14.0 for the customer's packages and inventory.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Id,

        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]
        $Version
    )

    $software = Assert-SqlWizardSoftwareEditor -Context $Context -CustomerId $Id -SkipArchives
    $text = if ([string]::IsNullOrWhiteSpace($Version)) { $null } else { ConvertTo-SqlWizardSsmsVersion -Version $Version }
    $action = if ($text) { "Require SSMS $text" } else { 'Follow the global SSMS version' }
    if (-not $PSCmdlet.ShouldProcess($software.CustomerName, $action)) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{
            Id        = $Id
            Version   = $text
            ChangedAt = if ($text) { [datetime]::UtcNow.ToString('o', [cultureinfo]::InvariantCulture) } else { $null }
            ChangedBy = if ($text) { $Context.UserName } else { $null }
        } -CommandText 'UPDATE Customer SET SsmsVersion = $Version, SsmsVersionChangedAt = $ChangedAt, SsmsVersionChangedBy = $ChangedBy WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set the required SSMS version of $($software.CustomerName) to '$text'." -Tag 'Customer', 'Software', 'Audit' -Data @{ CustomerId = $Id; SsmsVersion = $text; UserName = $Context.UserName }
    Get-SqlWizardCustomerSoftware -Context $Context -CustomerId $Id -SkipArchives
}
