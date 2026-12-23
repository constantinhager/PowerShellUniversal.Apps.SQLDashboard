function Find-SqlWizardAppStepModule {
    <#
    .SYNOPSIS
        Lists the step module versions a source offers, for the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Returns every stable version of the modules
        named SqlInstallSteps.* in the source, newest first, and whether the
        library holds it already. Nothing is downloaded or run.

    .PARAMETER SourceId
        ID of the step source, from Get-SqlWizardAppStepSource.

    .EXAMPLE
        Find-SqlWizardAppStepModule -SourceId $source.Id

        Lists the versions of the source.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $SourceId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Find-SqlWizardStepModule -Context $context -SourceId $SourceId
}
