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

    $readSettings = {
        param ($Json)
        if ($Json) {
            ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $baseline = & $readSettings (Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT Settings FROM BaselineProfile WHERE Id = 1;')

        $profileRow = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $version.DefinitionId } -CommandText @'
SELECT s.Settings AS SiteSettings, e.Settings AS EnvironmentSettings, e.MediaMode
FROM InstallDefinition d
JOIN SiteProfile s ON s.Id = d.SiteProfileId
JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId
WHERE d.Id = $Id;
'@
    }
    finally {
        $connection.Dispose()
    }

    foreach ($node in $version.Nodes) {
        $mergeParameters = @{
            Baseline    = $baseline
            Environment = if ($profileRow) { & $readSettings $profileRow.EnvironmentSettings } else { $null }
            Site        = if ($profileRow) { & $readSettings $profileRow.SiteSettings } else { $null }
            Definition  = $version.Answers
            Node        = $node
            MediaMode   = if ($profileRow) { $profileRow.MediaMode } else { $null }
        }
        Merge-SqlWizardConfiguration @mergeParameters
    }
}
