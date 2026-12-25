function Add-SqlWizardDefinitionVersionRecord {
    <#
    .SYNOPSIS
        Inserts the next definition version and its nodes inside a running transaction.

    .DESCRIPTION
        Numbers the new version one above the latest version of the definition,
        inserts it with its answers and the copy of its profile layers, and
        inserts one node row per node in the given order. The definition's
        current profile choice (DefinitionProfile) becomes the profiles of
        the new version that still exist, so a profile in use is not removed. It runs inside the caller's transaction and checks no
        permissions: Save-SqlWizardDefinitionVersion and
        Copy-SqlWizardDefinition check access first. Returns the ID of the new
        version.

    .PARAMETER Connection
        Open connection from Open-SqlWizardConnection to the wizard database.

    .PARAMETER Transaction
        Active immediate transaction on the connection, so version numbers
        cannot collide.

    .PARAMETER DefinitionId
        ID of the install definition that gets the new version.

    .PARAMETER Topology
        Topology of the version: Standalone, FCI, AG, or AGOnFCI.

    .PARAMETER SqlVersion
        SQL Server version key from the SqlVersion table, for example 2022.

    .PARAMETER Answers
        Wizard answers of the version, stored as JSON.

    .PARAMETER Node
        Nodes of the version in install order. Each needs ComputerName and may
        have MemoryGB, LogicalCores, Volumes, and Overrides.

    .PARAMETER Layers
        Baseline and chosen profiles to keep with the version, in the shape of Get-SqlWizardDefinitionLayer.

    .PARAMETER UserName
        Name of the user recorded as the creator of the version.

    .PARAMETER CustomStep
        The custom steps the version pins: objects with StepVersionId, Hash,
        Mode, and Parameters (a hashtable of values by parameter name).

    .EXAMPLE
        $versionId = Add-SqlWizardDefinitionVersionRecord -Connection $connection -Transaction $transaction -DefinitionId $id -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'SQL1' }) -Layers $layers -UserName 'alice'

        Inserts version 1 of a new definition with one node.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Connection,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Transaction,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(Mandatory)]
        [ValidateSet('Standalone', 'FCI', 'AG', 'AGOnFCI')]
        [string]
        $Topology,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SqlVersion,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Answers,

        [Parameter(Mandatory)]
        [ValidateCount(1, 64)]
        [System.Object[]]
        $Node,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Layers,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $UserName,

        [Parameter()]
        [AllowEmptyCollection()]
        [object[]]
        $CustomStep = @()
    )

    $versionId = [guid]::NewGuid().ToString()
    $nextVersion = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As Scalar -CommandText 'SELECT COALESCE(MAX(Version), 0) + 1 FROM DefinitionVersion WHERE DefinitionId = $DefinitionId;' -Parameter @{ DefinitionId = $DefinitionId }

    $layerDocument = [ordered]@{
        baseline = if ($Layers.Baseline -is [System.Collections.IDictionary]) { $Layers.Baseline } else { @{} }
        profiles = @(foreach ($layerProfile in @($Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
                [ordered]@{
                    layerId     = $layerProfile.LayerId
                    layerName   = $layerProfile.LayerName
                    profileId   = $layerProfile.ProfileId
                    profileName = $layerProfile.ProfileName
                    settings    = if ($layerProfile.Settings -is [System.Collections.IDictionary]) { $layerProfile.Settings } else { @{} }
                    modes       = if ($layerProfile.PSObject.Properties['ExecutionModes'] -and $layerProfile.ExecutionModes -is [System.Collections.IDictionary]) { $layerProfile.ExecutionModes } else { @{} }
                }
            })
    }

    $null = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As NonQuery -CommandText 'INSERT INTO DefinitionVersion (Id, DefinitionId, Version, Topology, SqlVersion, Answers, Layers, CreatedAt, CreatedBy) VALUES ($Id, $DefinitionId, $Version, $Topology, $SqlVersion, $Answers, $Layers, $CreatedAt, $CreatedBy);' -Parameter @{
        Id           = $versionId
        DefinitionId = $DefinitionId
        Version      = $nextVersion
        Topology     = $Topology
        SqlVersion   = $SqlVersion
        Answers      = ConvertTo-Json -InputObject $Answers -Depth 32 -Compress
        Layers       = ConvertTo-Json -InputObject $layerDocument -Depth 32 -Compress
        CreatedAt    = [datetime]::UtcNow.ToString('o')
        CreatedBy    = $UserName
    }

    $nodeOrder = 0
    foreach ($nodeItem in $Node) {
        $nodeOrder++
        if ([string]::IsNullOrWhiteSpace($nodeItem.ComputerName)) {
            throw "Node $nodeOrder has no ComputerName."
        }

        $null = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As NonQuery -CommandText 'INSERT INTO Node (Id, DefinitionVersionId, ComputerName, NodeOrder, MemoryGB, LogicalCores, Volumes, Overrides) VALUES ($Id, $DefinitionVersionId, $ComputerName, $NodeOrder, $MemoryGB, $LogicalCores, $Volumes, $Overrides);' -Parameter @{
            Id                  = [guid]::NewGuid().ToString()
            DefinitionVersionId = $versionId
            ComputerName        = [string]$nodeItem.ComputerName
            NodeOrder           = $nodeOrder
            MemoryGB            = $nodeItem.MemoryGB
            LogicalCores        = $nodeItem.LogicalCores
            Volumes             = if ($null -eq $nodeItem.Volumes) { '[]' } else { ConvertTo-Json -InputObject @($nodeItem.Volumes) -Depth 32 -Compress }
            Overrides           = if ($null -eq $nodeItem.Overrides) { '{}' } else { ConvertTo-Json -InputObject $nodeItem.Overrides -Depth 32 -Compress }
        }
    }

    # The version pins every custom step version with its hash, mode, and parameter values (plan P40).
    foreach ($customStepItem in @($CustomStep | Where-Object -FilterScript { $null -ne $_ })) {
        $null = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As NonQuery -CommandText 'INSERT INTO StepSelection (DefinitionVersionId, StepVersionId, Hash, Mode, Parameters) VALUES ($DefinitionVersionId, $StepVersionId, $Hash, $Mode, $Parameters);' -Parameter @{
            DefinitionVersionId = $versionId
            StepVersionId       = [string]$customStepItem.StepVersionId
            Hash                = [string]$customStepItem.Hash
            Mode                = [string]$customStepItem.Mode
            Parameters          = if ($customStepItem.Parameters -is [System.Collections.IDictionary]) { ConvertTo-Json -InputObject $customStepItem.Parameters -Depth 8 -Compress } else { '{}' }
        }
    }
    $null = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As NonQuery -CommandText 'DELETE FROM DefinitionProfile WHERE DefinitionId = $DefinitionId;' -Parameter @{ DefinitionId = $DefinitionId }
    $null = Invoke-SqlWizardQuery -Connection $Connection -Transaction $Transaction -As NonQuery -CommandText 'INSERT INTO DefinitionProfile (DefinitionId, LayerId, ProfileId) SELECT $DefinitionId, p.LayerId, p.Id FROM Profile p WHERE p.Id IN (SELECT value FROM json_each($Chosen));' -Parameter @{
        DefinitionId = $DefinitionId
        Chosen       = ConvertTo-Json -InputObject @($layerDocument.profiles | ForEach-Object -Process { [string]$_.profileId }) -Compress
    }

    $versionId
}
