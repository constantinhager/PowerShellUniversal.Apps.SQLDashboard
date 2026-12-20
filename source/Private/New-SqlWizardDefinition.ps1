function New-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Creates an install definition for one customer.

    .DESCRIPTION
        Inserts the identity of an install definition: customer, optional site
        profile, name, and owner. The answers come later as drafts and saved
        definition versions. The caller needs the Author permission on the
        customer. A customer, or a site profile of another customer, that the
        caller cannot access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER CustomerId
        ID of the customer that owns the definition.

    .PARAMETER Name
        Name of the definition: 1 to 63 letters, digits, or hyphens, starting
        with a letter or digit, unique within the customer regardless of case.

    .PARAMETER Owner
        Person or team responsible for the definition, shown in the definition list.

    .PARAMETER ProfileId
        IDs of the profiles whose defaults the definition uses, at most one
        per profile layer (phase 2 plan P33). Every profile must belong to the
        same customer.

    .EXAMPLE
        New-SqlWizardDefinition -Context $context -CustomerId $customer.Id -Name 'SQL-Dev-01' -Owner 'DBA team'

        Creates the install definition SQL-Dev-01 for the customer.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [ValidateScript({ -not (Test-SqlWizardValue -Kind DefinitionName -Value $_) })]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateLength(1, 256)]
        [string]
        $Owner,

        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]
        $ProfileId = @()
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Create install definition')) {
        return
    }

    $definitionId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $CustomerId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$CustomerId' was not found.")
        }

        $chosen = @{}
        foreach ($chosenProfileId in @($ProfileId | Where-Object -FilterScript { $_ })) {
            $profileRow = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT p.LayerId, l.CustomerId FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = $Id;' -Parameter @{ Id = $chosenProfileId }
            if (-not $profileRow -or $profileRow.CustomerId -ne $CustomerId) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$chosenProfileId' was not found.")
            }
            if ($chosen.ContainsKey($profileRow.LayerId)) {
                throw [System.ArgumentException]::new('A definition uses at most one profile per layer.')
            }
            $chosen[$profileRow.LayerId] = $chosenProfileId
        }

        $transaction = $connection.BeginTransaction()
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO InstallDefinition (Id, CustomerId, Name, Owner, CreatedAt, CreatedBy) VALUES ($Id, $CustomerId, $Name, $Owner, $CreatedAt, $CreatedBy);' -Parameter @{
                Id         = $definitionId
                CustomerId = $CustomerId
                Name       = $Name
                Owner      = $Owner
                CreatedAt  = [datetime]::UtcNow.ToString('o')
                CreatedBy  = $Context.UserName
            }
            foreach ($layerId in $chosen.Keys) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO DefinitionProfile (DefinitionId, LayerId, ProfileId) VALUES ($DefinitionId, $LayerId, $ProfileId);' -Parameter @{ DefinitionId = $definitionId; LayerId = $layerId; ProfileId = $chosen[$layerId] }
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

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) created install definition $Name for customer $CustomerId." -Tag 'Definition', 'Audit' -Data @{ DefinitionId = $definitionId; CustomerId = $CustomerId; UserName = $Context.UserName }
    Get-SqlWizardDefinition -Context $Context -Id $definitionId
}
