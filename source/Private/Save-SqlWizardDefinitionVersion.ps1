function Save-SqlWizardDefinitionVersion {
    <#
    .SYNOPSIS
        Saves the wizard answers as a new, immutable definition version.

    .DESCRIPTION
        Validates the whole definition with Test-SqlWizardDefinition, then
        inserts the next version of an install definition with its topology,
        SQL Server version, answers, and nodes, and removes the caller's draft
        of the definition, all in one transaction. The version keeps a copy of
        the baseline and of the chosen profiles as they are now, so later
        profile changes reach the definition only through a new version
        (phase 2 plan P33); a chosen profile that no longer exists, or two in
        one layer, is refused with an ArgumentException. An invalid definition is
        refused with an ArgumentException whose Data['ValidationErrors'] holds
        the errors. Saved versions are never changed (spec rule W4); every
        save adds a version. The caller needs the Author permission on the
        definition's customer; a definition the caller cannot access is
        reported as not found before any validation runs.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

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

    .PARAMETER ProfileId
        IDs of the chosen profiles, at most one per profile layer of the customer.

    .PARAMETER CustomStep
        The custom steps of wizard step 9: entries with stepVersionId, mode,
        and parameters. Each must still be Enabled or Deprecated for the
        customer and fit the topology; the version pins it with its hash.

    .EXAMPLE
        Save-SqlWizardDefinitionVersion -Context $context -DefinitionId $definition.Id -Topology Standalone -SqlVersion '2022' -Answers $answers -Node @(@{ ComputerName = 'SQL1'; MemoryGB = 32 })

        Saves the answers as the next version of the definition.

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

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [string[]]
        $ProfileId = @(),

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]
        $CustomStep = @()
    )
    $definitionRecord = Get-SqlWizardDefinition -Context $Context -Id $DefinitionId
    $pinnedSteps = @()
    $stepErrors = @()
    if ($definitionRecord -and @($CustomStep | Where-Object -FilterScript { $null -ne $_ }).Count -gt 0) {
        # A mode the chosen profiles set for a step's owner team wins and is what the version pins (plan P44).
        $chosenLayers = Get-SqlWizardDefinitionLayer -Context $Context -CustomerId $definitionRecord.CustomerId -ProfileId $ProfileId
        $stepChoices = @(Get-SqlWizardStepChoice -Context $Context -CustomerId $definitionRecord.CustomerId -Topology $Topology -Selected @($CustomStep) -ExecutionMode (Get-SqlWizardExecutionMode -Layers $chosenLayers))
        $stepErrors = @(Test-SqlWizardStepSelection -Choice $stepChoices)
        $pinnedSteps = @(foreach ($stepChoice in @($stepChoices | Where-Object -FilterScript { -not $_.BuiltIn -and $_.Selected })) {
                [pscustomobject]@{ StepVersionId = $stepChoice.Id; Hash = $stepChoice.Hash; Mode = $stepChoice.Mode; Parameters = $stepChoice.Values }
            })
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -Transaction $transaction -ItemType Definition -Id $DefinitionId -Permission Author)) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
            }

            $customerId = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As Scalar -CommandText 'SELECT CustomerId FROM InstallDefinition WHERE Id = $Id;' -Parameter @{ Id = $DefinitionId }
            $layers = Get-SqlWizardDefinitionLayer -Context $Context -CustomerId $customerId -ProfileId $ProfileId
            if ($layers.Ignored.Count -gt 0) {
                throw [System.ArgumentException]::new('A chosen profile no longer exists, or two chosen profiles share a layer. Choose the profiles in step 1 again; the version was not saved.')
            }
            $validationParameters = @{
                Topology            = $Topology
                SqlVersion          = $SqlVersion
                Answers             = Join-SqlWizardProfileAnswer -Answers $Answers -Layers $layers
                Node                = $Node
                SupportedSqlVersion = @((Get-SqlWizardSqlVersion -Context $Context).Version)
            }
            $validationErrors = @(Test-SqlWizardDefinition @validationParameters) + $stepErrors
            if ($validationErrors.Count -gt 0) {
                $details = ($validationErrors | ForEach-Object -Process { "step $($_.Step) $($_.Field): $($_.Message)" }) -join ' '
                Write-PSFMessage -Level Verbose -Message "Refused to save an invalid version of definition $DefinitionId for $($Context.UserName): $($validationErrors.Count) error(s)." -Tag 'Definition', 'Validation' -Data @{ DefinitionId = $DefinitionId; UserName = $Context.UserName; ErrorCount = $validationErrors.Count }
                $exception = [System.ArgumentException]::new("The definition is not valid and was not saved. $details")
                $exception.Data['ValidationErrors'] = $validationErrors
                throw $exception
            }


            $versionRecordParameters = @{
                Connection   = $connection
                Transaction  = $transaction
                DefinitionId = $DefinitionId
                Topology     = $Topology
                SqlVersion   = $SqlVersion
                Answers      = $Answers
                Node         = $Node
                Layers       = $layers
                UserName     = $Context.UserName
                CustomStep   = $pinnedSteps
            }
            $versionId = Add-SqlWizardDefinitionVersionRecord @versionRecordParameters

            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'DELETE FROM DefinitionDraft WHERE DefinitionId = $DefinitionId AND UserName = $UserName;' -Parameter @{
                DefinitionId = $DefinitionId
                UserName     = $Context.UserName
            }

            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) saved definition version $versionId of definition $DefinitionId." -Tag 'Definition', 'Audit' -Data @{ DefinitionId = $DefinitionId; DefinitionVersionId = $versionId; UserName = $Context.UserName }
    Get-SqlWizardDefinitionVersion -Context $Context -Id $versionId
}
