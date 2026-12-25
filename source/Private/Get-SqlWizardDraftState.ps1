function Get-SqlWizardDraftState {
    <#
    .SYNOPSIS
        Returns the wizard state of an install definition for a caller context.

    .DESCRIPTION
        Builds the state the wizard works on: the caller's draft when there is
        one, otherwise the latest saved version, otherwise defaults for a new
        definition (Standalone, the Engine feature, the default instance
        MSSQLSERVER, collation Latin1_General_CI_AS). The state holds the
        topology, SQL Server version, nodes as hashtables, the other answers,
        the computed defaults per node (max memory, MAXDOP, TempDB files, or
        $null where a node fact is missing), the wizard step to show, where
        the state came from (Draft, Version, or New), the definition, and the
        caller's permission. ProfileIds holds the chosen profiles (the
        draft's choice, otherwise the latest version's) and Layers the
        baseline and those profiles with their current settings, which the
        review merges and the next saved version keeps (phase 2 plan P33).
        CustomSteps holds the custom steps of wizard step 9, each with
        stepVersionId, mode, and parameters (plan P38).
        What a chosen profile sets wins over the definition: AppliedAnswers
        holds the answers with those values applied, as the wizard shows and
        checks them, and ProfileAnswers one record per setting the profiles
        set, marked Overridden where the definition stores its own value. A
        definition the caller cannot access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionId
        ID of the install definition.

    .EXAMPLE
        Get-SqlWizardDraftState -Context $context -DefinitionId $definition.Id

        Returns the state of a definition, starting at step 1 when nothing is saved yet.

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

    $definition = Get-SqlWizardDefinition -Context $Context -Id $DefinitionId
    if (-not $definition) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
    }

    $draft = Get-SqlWizardDefinitionDraft -Context $Context -DefinitionId $DefinitionId
    if ($draft) {
        $document = $draft.Answers
        $source = 'Draft'
        $currentStep = $draft.CurrentStep
        $updatedAt = $draft.UpdatedAt
    }
    elseif ($definition.LatestVersion -gt 0) {
        $version = Get-SqlWizardDefinitionVersion -Context $Context -DefinitionId $DefinitionId -Version $definition.LatestVersion
        $document = @{
            topology   = $version.Topology
            sqlVersion = $version.SqlVersion
            nodes      = @(foreach ($node in $version.Nodes) {
                    @{ ComputerName = $node.ComputerName; MemoryGB = $node.MemoryGB; LogicalCores = $node.LogicalCores; Volumes = @($node.Volumes) }
                })
            answers    = $version.Answers
            profiles   = @($version.Layers.Profiles.ProfileId)
            customSteps = @(foreach ($customStep in @($version.CustomSteps)) {
                    @{ stepVersionId = $customStep.StepVersionId; mode = $customStep.Mode; parameters = $customStep.Parameters }
                })
        }
        $source = 'Version'
        $currentStep = 1
        $updatedAt = $version.CreatedAt
    }
    else {
        $document = @{
            topology   = 'Standalone'
            sqlVersion = $null
            nodes      = @()
            answers    = @{ features = @('Engine'); instanceName = 'MSSQLSERVER'; collation = 'Latin1_General_CI_AS' }
        }
        $source = 'New'
        $currentStep = 1
        $updatedAt = $null
    }

    # A draft from before slice 3 has no profile choice: it keeps the definition's profiles.
    $profileIds = if ($document.Contains('profiles')) { @($document['profiles'] | Where-Object -FilterScript { $_ }) } else { @($definition.Profiles.ProfileId | Where-Object -FilterScript { $_ }) }
    $layers = Get-SqlWizardDefinitionLayer -Context $Context -CustomerId $definition.CustomerId -ProfileId $profileIds
    $answers = if ($document['answers'] -is [System.Collections.IDictionary]) { $document['answers'] } else { @{} }
    $nodes = @($document['nodes'] | Where-Object -FilterScript { $null -ne $_ })
    $computed = @(foreach ($node in $nodes) {
            # A fact typed as text stays text until it is fixed, so only whole numbers count.
            $memoryGB = if ($node['MemoryGB'] -is [int] -or $node['MemoryGB'] -is [long]) { $node['MemoryGB'] }
            $logicalCores = if ($node['LogicalCores'] -is [int] -or $node['LogicalCores'] -is [long]) { $node['LogicalCores'] }
            $defaults = Get-SqlWizardComputedDefault -MemoryGB $memoryGB -LogicalCores $logicalCores -Edition $answers['edition']
            [pscustomobject]@{ ComputerName = $node['ComputerName']; MaxMemoryMB = $defaults.maxMemoryMB; MaxDop = $defaults.maxDop; TempDbFileCount = $defaults.tempDbFileCount }
        })
    [pscustomobject]@{
        PSTypeName       = 'SqlWizard.DraftState'
        Definition       = $definition
        Permission       = $definition.Permission
        Source           = $source
        CurrentStep      = [Math]::Max(1, $currentStep)
        Topology         = $document['topology']
        SqlVersion       = $document['sqlVersion']
        Nodes            = $nodes
        Answers          = $answers
        ProfileIds       = @($layers.Profiles.ProfileId)
        CustomSteps      = @($document['customSteps'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })
        Layers           = $layers
        AppliedAnswers   = Join-SqlWizardProfileAnswer -Answers $answers -Layers $layers
        ProfileAnswers   = @(Join-SqlWizardProfileAnswer -Answers $answers -Layers $layers -Detail)
        ComputedDefaults = $computed
        UpdatedAt        = $updatedAt
    }
}
