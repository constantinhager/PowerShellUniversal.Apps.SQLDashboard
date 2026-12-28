function Remove-SqlWizardAppToolArchive {
    <#
    .SYNOPSIS
        Removes a customer's own tool archive, so its packages use the MSP's again.

    .DESCRIPTION
        Called from the app by the editor of the customer's software (a PSU
        Administrator for a customer the MSP manages, the customer's Admin
        role for a customer that manages its software); the user comes from
        the app's $User and $Roles. Deletes the customer's own archive of the
        tool (Use the MSP's on the Software page, plan P57). The MSP's
        archives are never removed here, and packages generated earlier keep
        the archive they carry.

    .PARAMETER CustomerId
        ID of the customer whose own archive is removed.

    .PARAMETER Name
        Name of the tool: MaintenanceSolution, WhoIsActive, or
        FirstResponderKit.

    .EXAMPLE
        Remove-SqlWizardAppToolArchive -CustomerId $customer.Id -Name MaintenanceSolution

        The customer's packages carry the MSP's maintenance solution again.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Void])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $software = Assert-SqlWizardSoftwareEditor -Context $context -CustomerId $CustomerId -SkipArchives
    $tool = Get-SqlWizardToolCatalog -Name $Name
    $filePath = Join-Path -Path (Get-SqlWizardCustomerToolArchivePath -CustomerId $CustomerId) -ChildPath "$Name.zip"
    if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
        throw [System.Management.Automation.ItemNotFoundException]::new("$($software.CustomerName) keeps no own archive of $($tool.Label).")
    }
    if (-not $PSCmdlet.ShouldProcess("$($tool.Label) archive of $($software.CustomerName)", 'Remove')) {
        return
    }
    Remove-Item -LiteralPath $filePath -Force
    Write-PSFMessage -Level Verbose -Message "$($context.UserName) removed the $($tool.Label) archive of $($software.CustomerName); its packages use the MSP's again." -Tag 'ToolArchive', 'Audit' -Data @{ Tool = $Name; CustomerId = $CustomerId; UserName = $context.UserName }
}
