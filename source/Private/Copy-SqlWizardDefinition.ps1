function Copy-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Clones a saved definition version into a new install definition.

    .DESCRIPTION
        Creates a new install definition for the same customer and site profile
        and saves the source version's topology, SQL Server version, answers,
        and nodes as its version 1, in one transaction (spec rule W3). The
        caller needs the Author permission on the source's customer; a source
        version the caller cannot access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionVersionId
        ID of the saved definition version to clone.

    .PARAMETER Name
        Name of the new install definition: 1 to 63 letters, digits, or
        hyphens, unique within the customer.

    .PARAMETER Owner
        Owner of the new definition. Defaults to the owner of the source
        definition.

    .EXAMPLE
        Copy-SqlWizardDefinition -Context $context -DefinitionVersionId $version.Id -Name 'SQL-Dev-02'

        Creates SQL-Dev-02 with the answers of the source version.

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
        $DefinitionVersionId,

        [Parameter(Mandatory)]
        [ValidateScript({ -not (Test-SqlWizardValue -Kind DefinitionName -Value $_) })]
        [string]
        $Name,

        [Parameter()]
        [ValidateLength(1, 256)]
        [string]
        $Owner
    )

    $source = Get-SqlWizardDefinitionVersion -Context $Context -Id $DefinitionVersionId
    if (-not $source) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Definition version '$DefinitionVersionId' was not found.")
    }

    $newDefinitionId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -Transaction $transaction -ItemType DefinitionVersion -Id $DefinitionVersionId -Permission Author)) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Definition version '$DefinitionVersionId' was not found.")
            }

            $sourceDefinition = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -CommandText 'SELECT CustomerId, Owner FROM InstallDefinition WHERE Id = $Id;' -Parameter @{ Id = $source.DefinitionId }

            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO InstallDefinition (Id, CustomerId, Name, Owner, CreatedAt, CreatedBy) VALUES ($Id, $CustomerId, $Name, $Owner, $CreatedAt, $CreatedBy);' -Parameter @{
                Id         = $newDefinitionId
                CustomerId = $sourceDefinition.CustomerId
                Name       = $Name
                Owner      = if ($Owner) { $Owner } else { $sourceDefinition.Owner }
                CreatedAt  = [datetime]::UtcNow.ToString('o')
                CreatedBy  = $Context.UserName
            }
            # The copy uses the same profiles as its source (phase 2 plan P33).
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO DefinitionProfile (DefinitionId, LayerId, ProfileId) SELECT $NewId, LayerId, ProfileId FROM DefinitionProfile WHERE DefinitionId = $SourceId;' -Parameter @{ NewId = $newDefinitionId; SourceId = $source.DefinitionId }

            $versionRecordParameters = @{
                Connection   = $connection
                Transaction  = $transaction
                DefinitionId = $newDefinitionId
                Topology     = $source.Topology
                SqlVersion   = $source.SqlVersion
                Answers      = $source.Answers
                Node         = $source.Nodes
                UserName     = $Context.UserName
            }
            $null = Add-SqlWizardDefinitionVersionRecord @versionRecordParameters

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

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) copied definition version $DefinitionVersionId to definition $newDefinitionId." -Tag 'Definition', 'Audit' -Data @{ SourceVersionId = $DefinitionVersionId; DefinitionId = $newDefinitionId; UserName = $Context.UserName }
    Get-SqlWizardDefinition -Context $Context -Id $newDefinitionId
}
