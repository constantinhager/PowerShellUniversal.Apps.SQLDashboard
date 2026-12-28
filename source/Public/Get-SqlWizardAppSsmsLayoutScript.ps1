function Get-SqlWizardAppSsmsLayoutScript {
    <#
    .SYNOPSIS
        Returns the layout script of a customer, for the Software page download.

    .DESCRIPTION
        Called from the app by the editor of the customer's software (a PSU
        Administrator for a customer the MSP manages, the customer's Admin
        role for a customer that manages its software); the user comes from
        the app's $User and $Roles. Returns the file name and the text of the
        script that creates or refreshes the customer's offline SSMS layout
        in its share, with the SSMS version the customer requires: its own,
        else the global one (see Get-SqlWizardSsmsLayoutScript). Needs the
        share and a required version.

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
    $software = Assert-SqlWizardSoftwareEditor -Context $context -CustomerId $CustomerId -SkipArchives
    if (-not $software.LayoutPath) {
        throw [System.InvalidOperationException]::new("Set the SSMS layout share of $($software.CustomerName) first.")
    }
    if (-not $software.RequiredSsms) {
        throw [System.InvalidOperationException]::new('Set the required SSMS version first.')
    }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.SsmsLayoutScript'
        FileName   = "Update-SsmsLayout-$($software.CustomerName).ps1"
        Content    = Get-SqlWizardSsmsLayoutScript -Path $software.LayoutPath -RequiredVersion $software.RequiredSsms -CustomerName $software.CustomerName
    }
}
