function Set-SqlWizardAppSsmsLayout {
    <#
    .SYNOPSIS
        Sets the share of a customer's offline SSMS layout, from the Software page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Packages of the customer that install SSMS
        install it from this share; an empty path clears it.

    .PARAMETER CustomerId
        Id of the customer whose layout share is set.

    .PARAMETER Path
        UNC path of the layout folder, for example \\fileserver\media\SSMS.

    .EXAMPLE
        Set-SqlWizardAppSsmsLayout -CustomerId $customer.Id -Path '\\fileserver\media\SSMS'

        Packages of the customer install SSMS from \\fileserver\media\SSMS.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]
        $Path
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($CustomerId, "Set the SSMS layout share to '$Path'")) {
        return
    }
    Set-SqlWizardCustomerSsmsLayout -Context $context -Id $CustomerId -Path $Path -Confirm:$false
}
