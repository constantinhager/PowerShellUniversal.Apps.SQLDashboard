function Assert-SqlWizardSoftwareEditor {
    <#
    .SYNOPSIS
        Returns a customer's software values when the caller may change them.

    .DESCRIPTION
        Throws ItemNotFoundException for a customer the caller has no role
        for, with the same message as for an unknown ID, so the error tells
        nothing about other customers. Throws UnauthorizedAccessException when
        the caller sees the customer but may not change its software: a PSU
        Administrator changes every customer's software, and the customer's
        Admin role also changes it when the customer manages it (plan P57).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, checked against the
        customer's software management.

    .PARAMETER CustomerId
        ID of the customer whose software the caller wants to change.

    .PARAMETER SkipArchives
        Leaves the archives out of the returned values, for changes that do
        not need them, such as the SSMS version.

    .EXAMPLE
        $software = Assert-SqlWizardSoftwareEditor -Context $context -CustomerId $customer.Id

        Throws unless the caller may change the customer's software.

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

        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter()]
        [switch]
        $SkipArchives
    )

    $software = Get-SqlWizardCustomerSoftware -Context $Context -CustomerId $CustomerId -SkipArchives:$SkipArchives
    if (-not $software) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer $CustomerId was not found.")
    }
    if (-not $software.CanEdit) {
        $message = if ($software.ManagedBy -eq 'Customer') {
            "$($software.CustomerName) manages its software; only its Admin role or a PSU Administrator changes it, on Customer > Software."
        }
        else {
            "The MSP manages the software of $($software.CustomerName); only a PSU Administrator changes it, on Administration > Software."
        }
        throw [System.UnauthorizedAccessException]::new($message)
    }
    $software
}
