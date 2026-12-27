function Get-SqlWizardVerificationProfile {
    <#
    .SYNOPSIS
        Returns the verification channel of a definition version and the profile that sets it.

    .DESCRIPTION
        Phase 2 plan P51: a profile of any layer may set the channel, the
        later layer wins, and without one the channel is Manual. The
        channel is operational, so it is read from the current profiles
        that the version's copy of the layers names, not from the copy.
        The profile that sets Manual owns the signing keys; ProfileId is
        empty when no profile sets a channel. Checks no permission: the
        caller has authorized the version.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext.

    .PARAMETER DefinitionVersionId
        ID of the definition version whose profiles are read.

    .EXAMPLE
        Get-SqlWizardVerificationProfile -Context $context -DefinitionVersionId $version.Id

        Returns Channel Manual, the ID of the profile Prod, and ProfileName 'Environment Prod'.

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

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ VersionId = $DefinitionVersionId } -CommandText @'
SELECT p.Id AS ProfileId, p.Name AS ProfileName, l.Name AS LayerName, p.VerificationChannel
FROM DefinitionVersion v, json_each(v.Layers, '$.profiles') j
JOIN Profile p ON p.Id = json_extract(j.value, '$.profileId')
JOIN ProfileLayer l ON l.Id = p.LayerId
WHERE v.Id = $VersionId AND p.VerificationChannel IS NOT NULL AND p.VerificationChannel <> ''
ORDER BY l.Position DESC
LIMIT 1;
'@)
    }
    finally {
        $connection.Dispose()
    }

    if ($row.Count -eq 0) {
        return [pscustomobject]@{
            PSTypeName  = 'SqlWizard.VerificationProfile'
            Channel     = 'Manual'
            ProfileId   = $null
            ProfileName = ''
        }
    }
    [pscustomobject]@{
        PSTypeName  = 'SqlWizard.VerificationProfile'
        Channel     = [string]$row[0].VerificationChannel
        ProfileId   = [string]$row[0].ProfileId
        ProfileName = "$($row[0].LayerName) $($row[0].ProfileName)"
    }
}
