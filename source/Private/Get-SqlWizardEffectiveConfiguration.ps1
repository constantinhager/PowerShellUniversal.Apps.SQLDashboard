function Get-SqlWizardEffectiveConfiguration {
    <#
    .SYNOPSIS
        Returns the effective configuration of every node of a definition version.

    .DESCRIPTION
        Reads a saved definition version with the caller's customer check,
        together with the baseline and the chosen profiles as they were when
        the version was saved, so later profile changes never change the
        package of a version (phase 2 plan P33). It merges the
        layers for each node with Merge-SqlWizardConfiguration and returns one
        effective configuration per node, in install order, with the origin of
        every setting. A version the caller cannot read returns nothing.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionVersionId
        ID of the saved definition version.

    .EXAMPLE
        Get-SqlWizardEffectiveConfiguration -Context $context -DefinitionVersionId $version.Id | ForEach-Object { $_.Origin['maxMemoryMB'] }

        Shows for each node whether max memory was computed or set by a layer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionVersionId
    )

    $version = Get-SqlWizardDefinitionVersion -Context $Context -Id $DefinitionVersionId
    if (-not $version) {
        return
    }

    # The baseline and profiles as they were when the version was saved (phase 2 plan P33).
    $layers = $version.Layers
    foreach ($node in $version.Nodes) {
        $mergeParameters = @{
            Baseline     = $layers.Baseline
            ProfileLayer = $layers.Profiles
            Definition   = $version.Answers
            Node         = $node
        }
        Merge-SqlWizardConfiguration @mergeParameters
    }
}
