function Remove-SqlWizardAppStepSource {
    <#
    .SYNOPSIS
        Removes a step source nothing was imported from, from the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. A source that an imported version came from
        stays as its record, and so does the built-in source.

    .PARAMETER Id
        ID of the step source, from Get-SqlWizardAppStepSource.

    .EXAMPLE
        Remove-SqlWizardAppStepSource -Id $source.Id

        Removes the source.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Id
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($Id, 'Remove the step source')) {
        return
    }
    Remove-SqlWizardStepSource -Context $context -Id $Id -Confirm:$false
}
