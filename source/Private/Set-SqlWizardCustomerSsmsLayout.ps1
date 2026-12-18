function Set-SqlWizardCustomerSsmsLayout {
    <#
    .SYNOPSIS
        Sets the share that holds a customer's offline SSMS layout.

    .DESCRIPTION
        The install files of SSMS never leave the customer network: each
        customer keeps the layout on a share of its own, created and
        refreshed with the script of Get-SqlWizardAppSsmsLayoutScript.
        Generate writes this path into the package of a definition that
        installs SSMS. Only a caller with the PSU role Administrator may set
        it; an empty path clears it.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Id
        Id of the customer whose layout share is set.

    .PARAMETER Path
        UNC path of the layout folder, for example
        \\fileserver\media\SSMS; empty clears it.

    .EXAMPLE
        Set-SqlWizardCustomerSsmsLayout -Context $context -Id $customer.Id -Path '\\fileserver\media\SSMS'

        Packages of this customer install SSMS from \\fileserver\media\SSMS.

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
        $Path
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the SSMS layout share of a customer.')
    }
    $text = if ($Path) { $Path.Trim().TrimEnd('\') } else { $null }
    if ($text) {
        $message = Test-SqlWizardValue -Kind 'UncPath' -Value $text
        if ($message) {
            throw [System.ArgumentException]::new("SSMS layout share: $message")
        }
    }
    $customer = Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer $Id was not found.")
    }
    if (-not $PSCmdlet.ShouldProcess($customer.Name, "Set the SSMS layout share to '$text'")) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $Id; Path = $text } -CommandText 'UPDATE Customer SET SsmsLayoutPath = $Path WHERE Id = $Id;'
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) set the SSMS layout share of $($customer.Name) to '$text'." -Tag 'Customer', 'Audit' -Data @{ CustomerId = $Id; SsmsLayoutPath = $text; UserName = $Context.UserName }
    Get-SqlWizardCustomer -Context $Context -Id $Id -IncludeDeactivated
}
