function Add-SqlWizardAppStepSource {
    <#
    .SYNOPSIS
        Registers a repository or folder as a step source, from the step library page.

    .DESCRIPTION
        Called from the app by a PSU Administrator; the user comes from the
        app's $User and $Roles. A repository is named as PSResourceGet knows
        it for the PSU service account; a folder is given by its full path.

    .PARAMETER Name
        Display name of the source, unique in the library.

    .PARAMETER Kind
        Repository for a PSResourceGet repository, Folder for a folder.

    .PARAMETER Location
        The repository name, or the full path of the folder.

    .EXAMPLE
        Add-SqlWizardAppStepSource -Name 'Lab feed' -Kind Repository -Location SqlWizardFeed

        Registers the repository SqlWizardFeed as a step source.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateSet('Repository', 'Folder')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [string]
        $Location
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $PSCmdlet.ShouldProcess($Name, "Register the step source $Kind $Location")) {
        return
    }
    Add-SqlWizardStepSource -Context $context -Name $Name.Trim() -Kind $Kind -Location $Location -Confirm:$false
}
