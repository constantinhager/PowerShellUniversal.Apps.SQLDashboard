function Get-SqlWizardProfileLayer {
    <#
    .SYNOPSIS
        Returns the profile layers that apply to an install definition.

    .DESCRIPTION
        Reads the settings of the global baseline profile and, when the
        definition uses a site profile, of that site profile, its environment
        profile, and the environment's media mode. The result feeds
        Merge-SqlWizardConfiguration for a saved version as well as for the
        caller's draft. The caller's access to the definition must be checked
        before; this function reads only profile data.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; its database path is used.

    .PARAMETER DefinitionId
        ID of the install definition.

    .EXAMPLE
        $layers = Get-SqlWizardProfileLayer -Context $context -DefinitionId $definition.Id

        Returns Baseline, Environment, Site, and MediaMode for the merge.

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
        $DefinitionId
    )

    $readSettings = {
        param ($Json)
        if ($Json) {
            ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $baseline = & $readSettings (Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT Settings FROM BaselineProfile WHERE Id = 1;')

        $profileRow = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $DefinitionId } -CommandText @'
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

    [pscustomobject]@{
        PSTypeName  = 'SqlWizard.ProfileLayer'
        Baseline    = $baseline
        Environment = if ($profileRow) { & $readSettings $profileRow.EnvironmentSettings } else { $null }
        Site        = if ($profileRow) { & $readSettings $profileRow.SiteSettings } else { $null }
        MediaMode   = if ($profileRow) { $profileRow.MediaMode } else { $null }
    }
}
