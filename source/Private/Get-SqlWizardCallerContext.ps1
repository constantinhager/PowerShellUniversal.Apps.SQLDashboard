function Get-SqlWizardCallerContext {
    <#
    .SYNOPSIS
        Builds the data context from the PSU user who calls an app command.

    .DESCRIPTION
        Reads the variables $User and $Roles that PowerShell Universal sets in
        every app endpoint from the session state of the calling scope, and
        returns a data context for them. Pages therefore never pass a user
        name or roles to the app commands, so they cannot act for anybody
        else. Throws when the caller has no $User, for example outside an app.

    .PARAMETER SessionState
        Session state of the caller, $PSCmdlet.SessionState of the public
        command that the page called.

    .EXAMPLE
        $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState

        Returns the data context of the signed-in PSU user.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Management.Automation.SessionState]
        $SessionState
    )

    $userName = [string]$SessionState.PSVariable.GetValue('User')
    if ([string]::IsNullOrWhiteSpace($userName)) {
        throw [System.UnauthorizedAccessException]::new('The wizard commands run only inside the PowerShell Universal app, for a signed-in user.')
    }

    $roles = foreach ($role in @($SessionState.PSVariable.GetValue('Roles'))) {
        if (-not [string]::IsNullOrWhiteSpace([string]$role)) {
            [string]$role
        }
    }

    New-SqlWizardDataContext -UserName $userName -Role ([string[]]@($roles))
}
