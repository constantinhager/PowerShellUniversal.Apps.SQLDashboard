function Get-SqlWizardEffectiveConfiguration {
    <#
    .SYNOPSIS
        Returns the effective configuration of every node of a definition version.

    .DESCRIPTION
        Reads a saved definition version with the caller's customer check,
        then the baseline profile and, when the definition uses a site
        profile, that site profile and its environment profile. It merges the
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

    $layers = Get-SqlWizardProfileLayer -Context $Context -DefinitionId $version.DefinitionId
    foreach ($node in $version.Nodes) {
        $mergeParameters = @{
            Baseline    = $layers.Baseline
            Environment = $layers.Environment
            Site        = $layers.Site
            Definition  = $version.Answers
            Node        = $node
            MediaMode   = $layers.MediaMode
        }
        Merge-SqlWizardConfiguration @mergeParameters
    }
}
