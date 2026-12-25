function Get-SqlWizardAppStepReadme {
    <#
    .SYNOPSIS
        Returns the README of an imported step, for the step details.

    .DESCRIPTION
        Called from the app by a PSU Administrator or a step maintainer; the
        user comes from the app's $User and $Roles. Reads the README.md of
        the step version from the step cache as text; an empty string when
        the step has none.

    .PARAMETER StepVersionId
        ID of the step version, from Get-SqlWizardAppStepLibrary.

    .EXAMPLE
        Get-SqlWizardAppStepReadme -StepVersionId $step.Id

        Returns the Markdown text of the step's README.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]
        $StepVersionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardStepReadme -Context $context -StepVersionId $StepVersionId
}
