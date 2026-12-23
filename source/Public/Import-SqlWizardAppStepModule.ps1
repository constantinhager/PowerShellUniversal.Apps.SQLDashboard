function Import-SqlWizardAppStepModule {
    <#
    .SYNOPSIS
        Checks and imports one step module version, from the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. Returns Status Imported with the checked
        steps, or Status Refused with every reason; a refused version leaves
        nothing behind. No file of the module is run.

    .PARAMETER SourceId
        ID of the step source, from Get-SqlWizardAppStepSource.

    .PARAMETER ModuleName
        Name of the module, SqlInstallSteps.<Name>.

    .PARAMETER Version
        Version of the module, for example 1.0.0.

    .EXAMPLE
        Import-SqlWizardAppStepModule -SourceId $source.Id -ModuleName SqlInstallSteps.Lab -Version 1.0.0

        Imports SqlInstallSteps.Lab 1.0.0, or returns why it was refused.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $SourceId,

        [Parameter(Mandatory)]
        [string]
        $ModuleName,

        [Parameter(Mandatory)]
        [string]
        $Version
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess("$ModuleName $Version", 'Import the step module version')) {
        return
    }
    Import-SqlWizardStepModule -Context $context -SourceId $SourceId -ModuleName $ModuleName -Version $Version -Confirm:$false
}
