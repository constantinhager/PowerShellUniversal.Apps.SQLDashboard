function Get-SqlWizardDefinitionVersion {
    <#
    .SYNOPSIS
        Returns saved definition versions with their nodes.

    .DESCRIPTION
        Returns one definition version by ID, or the versions of one install
        definition, newest first, optionally only one version number. Each
        result holds the answers as a hashtable, its nodes in install order,
        and Layers: the baseline and the chosen profiles with the settings
        they had when the version was saved (phase 2 plan P33), in the shape
        of Get-SqlWizardDefinitionLayer. CustomSteps lists the custom step
        versions the version pins, in run order, with their hash, mode, and
        parameter values (phase 2 plan P40).
        The package generator reads versions through this function, so
        generating from a guessed ID of another customer finds nothing. A
        version the caller cannot read is never returned.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of one definition version.

    .PARAMETER DefinitionId
        ID of the install definition whose versions are returned.

    .PARAMETER Version
        Version number within the definition, used with -DefinitionId.

    .EXAMPLE
        Get-SqlWizardDefinitionVersion -Context $context -DefinitionId $definition.Id | Select-Object -First 1

        Returns the latest saved version of the definition.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(DefaultParameterSetName = 'ById')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory, ParameterSetName = 'ById')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory, ParameterSetName = 'ByDefinition')]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(ParameterSetName = 'ByDefinition')]
        [ValidateRange(1, [int]::MaxValue)]
        [int]
        $Version
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed      = ConvertTo-Json -InputObject @($access.Keys) -Compress
            Id           = if ($PSCmdlet.ParameterSetName -eq 'ById') { $Id } else { $null }
            DefinitionId = if ($PSCmdlet.ParameterSetName -eq 'ByDefinition') { $DefinitionId } else { $null }
            Version      = if ($PSBoundParameters.ContainsKey('Version')) { $Version } else { $null }
        }
        $versionRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT v.Id, v.DefinitionId, d.CustomerId, v.Version, v.Topology, v.SqlVersion, v.Answers, v.Layers, v.CreatedAt, v.CreatedBy
FROM DefinitionVersion v
JOIN InstallDefinition d ON d.Id = v.DefinitionId
WHERE d.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($Id IS NULL OR v.Id = $Id)
  AND ($DefinitionId IS NULL OR v.DefinitionId = $DefinitionId)
  AND ($Version IS NULL OR v.Version = $Version)
ORDER BY v.Version DESC;
'@)

        foreach ($versionRow in $versionRows) {
            $nodeRows = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT ComputerName, NodeOrder, MemoryGB, LogicalCores, Volumes, Overrides FROM Node WHERE DefinitionVersionId = $Id ORDER BY NodeOrder;' -Parameter @{ Id = $versionRow.Id }
            $nodes = foreach ($nodeRow in $nodeRows) {
                [pscustomobject]@{
                    PSTypeName   = 'SqlWizard.Node'
                    ComputerName = $nodeRow.ComputerName
                    NodeOrder    = [int]$nodeRow.NodeOrder
                    MemoryGB     = if ($null -ne $nodeRow.MemoryGB) { [int]$nodeRow.MemoryGB } else { $null }
                    LogicalCores = if ($null -ne $nodeRow.LogicalCores) { [int]$nodeRow.LogicalCores } else { $null }
                    Volumes      = ConvertFrom-Json -InputObject $nodeRow.Volumes -AsHashtable -NoEnumerate -Depth 32
                    Overrides    = ConvertFrom-Json -InputObject $nodeRow.Overrides -AsHashtable -NoEnumerate -Depth 32
                }
            }

            $selectionQuery = 'SELECT s.StepVersionId, s.Hash, s.Mode, s.Parameters, v.Name, v.Version, v.Phase, v.OrderNumber, v.OwnerTeam, m.ModuleName, m.Version AS ModuleVersion FROM StepSelection s JOIN StepVersion v ON v.Id = s.StepVersionId JOIN StepModuleVersion m ON m.Id = v.ModuleVersionId WHERE s.DefinitionVersionId = $Id;'
            $customSteps = @(foreach ($selectionRow in @(Invoke-SqlWizardQuery -Connection $connection -CommandText $selectionQuery -Parameter @{ Id = $versionRow.Id })) {
                    [pscustomobject]@{
                        PSTypeName    = 'SqlWizard.StepSelection'
                        StepVersionId = $selectionRow.StepVersionId
                        Name          = $selectionRow.Name
                        Version       = $selectionRow.Version
                        ModuleName    = $selectionRow.ModuleName
                        ModuleVersion = $selectionRow.ModuleVersion
                        Phase         = $selectionRow.Phase
                        Order         = [int]$selectionRow.OrderNumber
                        OwnerTeam     = $selectionRow.OwnerTeam
                        Hash          = $selectionRow.Hash
                        Mode          = $selectionRow.Mode
                        Parameters    = ConvertFrom-Json -InputObject $selectionRow.Parameters -AsHashtable -Depth 8
                    }
                })
            $layerDocument = ConvertFrom-Json -InputObject $versionRow.Layers -AsHashtable -Depth 32
            $layers = [pscustomobject]@{
                PSTypeName = 'SqlWizard.DefinitionLayer'
                Baseline   = if ($layerDocument['baseline'] -is [System.Collections.IDictionary]) { $layerDocument['baseline'] } else { @{} }
                Profiles   = @(foreach ($layerProfile in @($layerDocument['profiles'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                        [pscustomobject]@{
                            LayerId        = $layerProfile['layerId']
                            LayerName      = $layerProfile['layerName']
                            ProfileId      = $layerProfile['profileId']
                            ProfileName    = $layerProfile['profileName']
                            Origin         = "$($layerProfile['layerName']) $($layerProfile['profileName'])"
                            Settings       = if ($layerProfile['settings'] -is [System.Collections.IDictionary]) { $layerProfile['settings'] } else { @{} }
                            ExecutionModes = if ($layerProfile['modes'] -is [System.Collections.IDictionary]) { $layerProfile['modes'] } else { @{} }
                        }
                    })
                Ignored    = @()
            }

            [pscustomobject]@{
                PSTypeName   = 'SqlWizard.DefinitionVersion'
                Id           = $versionRow.Id
                DefinitionId = $versionRow.DefinitionId
                CustomerId   = $versionRow.CustomerId
                Version      = [int]$versionRow.Version
                Topology     = $versionRow.Topology
                SqlVersion   = $versionRow.SqlVersion
                Answers      = ConvertFrom-Json -InputObject $versionRow.Answers -AsHashtable -NoEnumerate -Depth 32
                Nodes        = @($nodes)
                Layers       = $layers
                CustomSteps  = @($customSteps | Sort-Object -Property @{ Expression = { [array]::IndexOf((Get-SqlWizardStepManifestRule).Phases, $_.Phase) } }, Order, Name)
                CreatedAt    = $versionRow.CreatedAt
                CreatedBy    = $versionRow.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
