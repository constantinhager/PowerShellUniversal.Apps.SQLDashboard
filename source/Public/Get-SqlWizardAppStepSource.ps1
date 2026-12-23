function Get-SqlWizardAppStepSource {
    <#
    .SYNOPSIS
        Lists the step sources, for the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Returns every registered repository and
        folder, and the built-in source of the sample module, with the
        number of versions imported from each.

    .EXAMPLE
        Get-SqlWizardAppStepSource

        Lists the step sources.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    Get-SqlWizardStepSource -Context $context
}
