function Get-SqlWizardExecutionMode {
    <#
    .SYNOPSIS
        Merges the execution modes per owner team of the chosen profiles.

    .DESCRIPTION
        Walks the chosen profiles in layer order and keeps, per owner team,
        the mode of the last profile that sets one, with that profile as its
        origin, for example Environment Prod (phase 2 plan P43). A team no
        chosen profile sets is missing from the result: its steps keep the
        mode chosen in step 9, and the built-in steps run as Execute. The team
        SQL never appears, because it always runs as Execute. Keys compare in
        any letter case, as the step manifests may write a team differently.

    .PARAMETER Layers
        Baseline and chosen profiles, in the shape of Get-SqlWizardDefinitionLayer
        or of a saved version's Layers.

    .EXAMPLE
        $modes = Get-SqlWizardExecutionMode -Layers $state.Layers
        $modes['AD'].Mode

        Returns Handoff when Environment Prod sets the team AD to Handoff.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Hashtable])]
    param (
        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Object]
        $Layers
    )

    $modes = @{}
    foreach ($layerProfile in @($Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
        $profileModes = if ($layerProfile.PSObject.Properties['ExecutionModes']) { $layerProfile.ExecutionModes } else { $null }
        if ($profileModes -isnot [System.Collections.IDictionary]) {
            continue
        }
        foreach ($team in $profileModes.Keys) {
            $mode = [string]$profileModes[$team]
            if ([string]$team -eq 'SQL' -or $mode -notin 'Execute', 'Verify', 'Handoff') {
                continue
            }
            $modes[[string]$team] = [pscustomobject]@{
                PSTypeName = 'SqlWizard.ExecutionMode'
                Team       = [string]$team
                Mode       = $mode
                Origin     = [string]$layerProfile.Origin
            }
        }
    }
    $modes
}
