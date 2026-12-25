function Get-SqlWizardStepLibrary {
    <#
    .SYNOPSIS
        Lists the imported step module versions with their steps.

    .DESCRIPTION
        Returns every imported step module version, newest first per module,
        with its status (Imported, Deprecated, Retired), source, hash, and
        steps. Each step carries its manifest fields. With -CustomerId each
        step also carries its State for that customer: Off when the customer
        has no row for it (plan P36), else Enabled, Deprecated, or Retired,
        and UsedBy, the customer's definitions whose latest version uses the
        step. Without -CustomerId each step carries EnabledFor, the names of
        the customers that have it Enabled or Deprecated.
        Without -CustomerId only an Administrator may list the library; with
        it, anyone who may read the customer.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Adds the state of every step for this customer.

    .EXAMPLE
        Get-SqlWizardStepLibrary -Context $context -CustomerId $customerId

        Lists the library with the customer's state of each step.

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

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if ($CustomerId) {
            $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
            if (-not $access.ContainsKey($CustomerId)) {
                throw [System.UnauthorizedAccessException]::new('You have no access to this customer.')
            }
        }
        elseif (-not $Context.IsAdministrator) {
            throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator manages the step library.')
        }
        $modules = @(Invoke-SqlWizardQuery -Connection $connection -CommandText @'
SELECT m.Id, m.ModuleName, m.Version, m.Hash, m.Status, m.ImportedAt, m.ImportedBy, s.Name AS SourceName, s.Kind AS SourceKind
FROM StepModuleVersion m JOIN StepSource s ON s.Id = m.SourceId;
'@)
        $steps = @(Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Id, ModuleVersionId, Name, Version, Phase, OrderNumber, Scope, OwnerTeam, Manifest, Hash FROM StepVersion;')
        $states = @{}
        $usedBy = @{}
        $enabledFor = @{}
        if ($CustomerId) {
            foreach ($row in Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT StepVersionId, State, ChangedAt, ChangedBy FROM CustomerStep WHERE CustomerId = $CustomerId;' -Parameter @{ CustomerId = $CustomerId }) {
                $states[$row.StepVersionId] = $row
            }
            # The definitions whose latest saved version pins a step (the rule of Set-SqlWizardCustomerStep).
            $usedQuery = 'SELECT s.StepVersionId, d.Name FROM StepSelection s JOIN DefinitionVersion v ON v.Id = s.DefinitionVersionId JOIN InstallDefinition d ON d.Id = v.DefinitionId WHERE d.CustomerId = $CustomerId AND v.Version = (SELECT MAX(Version) FROM DefinitionVersion WHERE DefinitionId = d.Id) ORDER BY d.Name;'
            foreach ($row in Invoke-SqlWizardQuery -Connection $connection -CommandText $usedQuery -Parameter @{ CustomerId = $CustomerId }) {
                $usedBy[$row.StepVersionId] = @($usedBy[$row.StepVersionId] | Where-Object -FilterScript { $_ }) + [string]$row.Name
            }
        }
        else {
            $enabledQuery = "SELECT s.StepVersionId, c.Name FROM CustomerStep s JOIN Customer c ON c.Id = s.CustomerId WHERE s.State IN ('Enabled', 'Deprecated') AND c.DeactivatedAt IS NULL ORDER BY c.Name;"
            foreach ($row in Invoke-SqlWizardQuery -Connection $connection -CommandText $enabledQuery) {
                $enabledFor[$row.StepVersionId] = @($enabledFor[$row.StepVersionId] | Where-Object -FilterScript { $_ }) + [string]$row.Name
            }
        }
    }
    finally {
        $connection.Dispose()
    }

    foreach ($module in @($modules | Sort-Object -Property ModuleName, @{ Expression = { [version]$_.Version }; Descending = $true })) {
        $moduleSteps = foreach ($step in @($steps | Where-Object -Property ModuleVersionId -EQ $module.Id | Sort-Object -Property OrderNumber, Name)) {
            $manifest = ConvertFrom-Json -InputObject $step.Manifest -AsHashtable -Depth 16
            $state = $states[$step.Id]
            [pscustomobject]@{
                PSTypeName     = 'SqlWizard.LibraryStep'
                Id             = $step.Id
                Name           = $step.Name
                Version        = $step.Version
                Description    = [string]$manifest['Description']
                Owner          = [string]$manifest['Owner']
                OwnerTeam      = $step.OwnerTeam
                Phase          = $step.Phase
                Order          = [int]$step.OrderNumber
                Scope          = $step.Scope
                Topologies     = [string[]]@($manifest['Topologies'])
                ExecutionModes = [string[]]@($manifest['ExecutionModes'])
                RequiresReboot = [bool]$manifest['RequiresReboot']
                DependsOn      = [string[]]@($manifest['DependsOn'] | Where-Object -FilterScript { $_ })
                Parameters     = @($manifest['Parameters'] | Where-Object -FilterScript { $_ })
                Manifest       = $manifest
                Hash           = $step.Hash
                State          = if (-not $CustomerId) { $null } elseif ($state) { $state.State } else { 'Off' }
                StateChangedAt = if ($state) { $state.ChangedAt } else { $null }
                StateChangedBy = if ($state) { $state.ChangedBy } else { $null }
                UsedBy         = [string[]]@($usedBy[$step.Id] | Where-Object -FilterScript { $_ })
                EnabledFor     = [string[]]@($enabledFor[$step.Id] | Where-Object -FilterScript { $_ })
            }
        }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.LibraryModule'
            Id         = $module.Id
            ModuleName = $module.ModuleName
            Version    = $module.Version
            Status     = $module.Status
            Hash       = $module.Hash
            SourceName = $module.SourceName
            SourceKind = $module.SourceKind
            ImportedAt = $module.ImportedAt
            ImportedBy = $module.ImportedBy
            Steps      = @($moduleSteps)
        }
    }
}
