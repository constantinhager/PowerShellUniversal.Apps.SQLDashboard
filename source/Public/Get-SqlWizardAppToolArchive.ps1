function Get-SqlWizardAppToolArchive {
    <#
    .SYNOPSIS
        Lists the archives of the optional tools, for the Tool archives page and wizard step 8.

    .DESCRIPTION
        Called from the app by a signed-in user; the user comes from the
        app's $User and $Roles. Returns one entry per optional tool with its
        archive state: whether the archive is there, its size, date, and
        SHA-256. Packages carry the archives of the tools their definition
        chooses, so a chosen tool without an archive blocks Generate. The
        list holds no customer data, so every app user may read it.

    .PARAMETER Name
        Name of one tool, for example WhoIsActive. Without it, every tool is
        returned.

    .EXAMPLE
        Get-SqlWizardAppToolArchive

        Lists the three tools with their archive state.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name
    )

    $null = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $archiveParameters = @{}
    if ($Name) {
        $archiveParameters['Name'] = $Name
    }
    Get-SqlWizardToolArchive @archiveParameters
}
