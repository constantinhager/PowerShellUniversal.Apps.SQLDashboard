function Get-SqlWizardCustomerToolArchivePath {
    <#
    .SYNOPSIS
        Returns the folder of a customer's own tool archives.

    .DESCRIPTION
        A customer that keeps its own community tool archives (plan P57) has
        them in customers\<customer id> below the tool archive folder; an
        archive found there replaces the MSP's archive of the same tool for
        that customer's packages. The customer ID must be a GUID, so the path
        never leaves the tool archive folder.

    .PARAMETER CustomerId
        ID of the customer, a GUID as the Customer table stores it.

    .PARAMETER Path
        Tool archive folder of the MSP; by default the setting
        SqlInstallWizard.ToolArchive.Path.

    .EXAMPLE
        Get-SqlWizardCustomerToolArchivePath -CustomerId $customer.Id

        Returns the folder that holds the customer's own archives.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([System.String])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path = (Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path')
    )

    $parsed = [guid]::Empty
    if (-not [guid]::TryParse($CustomerId, [ref]$parsed)) {
        throw [System.ArgumentException]::new("'$CustomerId' is not a customer ID.")
    }
    Join-Path -Path (Join-Path -Path $Path -ChildPath 'customers') -ChildPath $parsed.ToString()
}
