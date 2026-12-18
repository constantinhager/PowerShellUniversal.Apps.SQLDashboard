function Get-SqlWizardAppSsmsLayoutScript {
    <#
    .SYNOPSIS
        Returns the layout script of a customer, for the Software page download.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Returns the file name and the text of the
        script that creates or refreshes the customer's offline SSMS layout
        in its share, with the required SSMS version (see
        Get-SqlWizardSsmsLayoutScript). Needs the share and the required
        version to be set.

    .PARAMETER CustomerId
        Id of the customer whose layout share the script fills.

    .EXAMPLE
        $script = Get-SqlWizardAppSsmsLayoutScript -CustomerId $customer.Id

        Returns FileName and Content of the script for the customer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can download the SSMS layout script.')
    }
    $customer = Get-SqlWizardCustomer -Context $context -Id $CustomerId -IncludeDeactivated
    if (-not $customer) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Customer $CustomerId was not found.")
    }
    if (-not $customer.SsmsLayoutPath) {
        throw [System.InvalidOperationException]::new("Set the SSMS layout share of $($customer.Name) first.")
    }
    $requirement = Get-SqlWizardSoftwareRequirement -Context $context -Name 'SSMS'
    if (-not $requirement) {
        throw [System.InvalidOperationException]::new('Set the required SSMS version first.')
    }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.SsmsLayoutScript'
        FileName   = "Update-SsmsLayout-$($customer.Name).ps1"
        Content    = Get-SqlWizardSsmsLayoutScript -Path $customer.SsmsLayoutPath -RequiredVersion $requirement.Version -CustomerName $customer.Name
    }
}
