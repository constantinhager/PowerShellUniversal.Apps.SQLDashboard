function Set-SqlWizardAppStepModuleStatus {
    <#
    .SYNOPSIS
        Retires a step module version or takes it back, from the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Retired removes the version's steps from
        every customer's choices and is refused while a definition's latest
        version uses one of them; Deprecated takes a retired version back.

    .PARAMETER ModuleVersionId
        ID of the module version, from Get-SqlWizardAppStepLibrary.

    .PARAMETER Status
        Retired, or Deprecated to take a retired version back.

    .EXAMPLE
        Set-SqlWizardAppStepModuleStatus -ModuleVersionId $module.Id -Status Retired

        Retires the module version.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $ModuleVersionId,

        [Parameter(Mandatory)]
        [ValidateSet('Retired', 'Deprecated')]
        [string]
        $Status
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($ModuleVersionId, "Set the status $Status")) {
        return
    }
    Set-SqlWizardStepModuleStatus -Context $context -ModuleVersionId $ModuleVersionId -Status $Status -Confirm:$false
}
