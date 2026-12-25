function Get-SqlWizardAppProfileEditorMode {
    <#
    .SYNOPSIS
        Reads the execution modes per owner team from the profile editor.

    .DESCRIPTION
        Returns a hashtable with one entry per owner team for
        Set-SqlWizardAppProfileSetting -ExecutionMode (phase 2 plan P43). The
        choices have the IDs that Show-SqlWizardAppProfileEditor gives them:
        profileMode- and the team name. Not set becomes an empty value, which
        leaves the team to the other profiles.

    .PARAMETER Team
        Names of the customer's owner teams, as the editor lists them.

    .EXAMPLE
        $modes = Get-SqlWizardAppProfileEditorMode -Team $editor.OwnerTeams

        Reads the mode of every owner team from the page.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param (
        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]
        $Team = @()
    )

    $modes = @{}
    foreach ($teamName in $Team) {
        $element = Get-UDElement -Id "profileMode-$teamName"
        $value = if ($element -is [System.Collections.IDictionary]) { [string]$element['value'] } elseif ($element) { [string]$element.value } else { '' }
        $modes[$teamName] = if ($value -in 'Execute', 'Verify', 'Handoff') { $value } else { '' }
    }
    $modes
}
