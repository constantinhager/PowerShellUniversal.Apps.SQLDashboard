function Get-SqlWizardDefinitionLayer {
    <#
    .SYNOPSIS
        Returns the profile settings that apply to an install definition.

    .DESCRIPTION
        Reads the settings of the global baseline profile and of the profiles
        the definition chose, at most one per profile layer of its customer,
        in the order of the layers (phase 2 plan P33). The result feeds
        Merge-SqlWizardConfiguration for a saved version as well as for the
        caller's draft. Each profile carries the label the merge records as
        the origin of its values, for example Environment Prod. The caller's
        access to the definition must be checked before; this function reads
        only profile data.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; its database path is used.

    .PARAMETER DefinitionId
        ID of the install definition.

    .EXAMPLE
        $layers = Get-SqlWizardDefinitionLayer -Context $context -DefinitionId $definition.Id

        Returns Baseline and Profiles for the merge.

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
        $settings = if ($Json) { ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32 } else { $null }
        if ($null -eq $settings) { @{} } else { $settings }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $baselineJson = Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT Settings FROM BaselineProfile WHERE Id = 1;'
        $profileRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $DefinitionId } -CommandText @'
SELECT l.Id AS LayerId, l.Name AS LayerName, p.Id AS ProfileId, p.Name AS ProfileName, p.Settings
FROM DefinitionProfile dp
JOIN ProfileLayer l ON l.Id = dp.LayerId
JOIN Profile p ON p.Id = dp.ProfileId
WHERE dp.DefinitionId = $Id
ORDER BY l.Position;
'@)
    }
    finally {
        $connection.Dispose()
    }

    [pscustomobject]@{
        PSTypeName = 'SqlWizard.DefinitionLayer'
        Baseline   = if ($baselineJson) { & $readSettings $baselineJson } else { $null }
        Profiles   = @(foreach ($row in $profileRows) {
                [pscustomobject]@{
                    LayerId     = $row.LayerId
                    LayerName   = $row.LayerName
                    ProfileId   = $row.ProfileId
                    ProfileName = $row.ProfileName
                    Origin      = "$($row.LayerName) $($row.ProfileName)"
                    Settings    = & $readSettings $row.Settings
                }
            })
    }
}
