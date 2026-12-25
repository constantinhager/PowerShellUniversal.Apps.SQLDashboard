function Get-SqlWizardProfileLayer {
    <#
    .SYNOPSIS
        Returns the profile layers of the caller's customers with their profiles.

    .DESCRIPTION
        Returns the layers each customer defined, such as Environment,
        Application, or Site, in merge order, each with its profiles (phase 2
        plan P33). A profile carries its settings, its policy rules (plan P34),
        the number of definitions
        that chose it, and who changed it last. Only customers the caller has
        a role for are read, so nobody sees another customer's layers.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Returns only the layers of this customer.

    .PARAMETER Id
        Returns only this layer.

    .PARAMETER ProfileId
        Returns only the layer that holds this profile, with all its profiles.

    .EXAMPLE
        Get-SqlWizardProfileLayer -Context $context -CustomerId $customer.Id

        Returns the customer's layers in merge order with their profiles.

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
        [string]
        $CustomerId,

        [Parameter()]
        [string]
        $Id,

        [Parameter()]
        [string]
        $ProfileId
    )

    $readSettings = {
        param ($Json)
        $settings = if ($Json) { ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32 } else { $null }
        if ($null -eq $settings) { @{} } else { $settings }
    }

    $readPolicies = {
        param ($Json)
        $rules = if ($Json) { ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 32 } else { $null }
        foreach ($rule in @($rules | Where-Object -FilterScript { $null -ne $_ })) {
            $rule
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }
        $queryParameters = @{
            Allowed    = ConvertTo-Json -InputObject @($access.Keys) -Compress
            CustomerId = if ($CustomerId) { $CustomerId } else { $null }
            Id         = if ($Id) { $Id } else { $null }
            ProfileId  = if ($ProfileId) { $ProfileId } else { $null }
        }
        $layerRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT l.Id, l.CustomerId, c.Name AS CustomerName, l.Name, l.Position
FROM ProfileLayer l
JOIN Customer c ON c.Id = l.CustomerId
WHERE l.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($CustomerId IS NULL OR l.CustomerId = $CustomerId)
  AND ($Id IS NULL OR l.Id = $Id)
  AND ($ProfileId IS NULL OR l.Id = (SELECT LayerId FROM Profile WHERE Id = $ProfileId))
ORDER BY c.Name, l.Position;
'@)
        if ($layerRows.Count -eq 0) {
            return
        }
        $profileRows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ LayerIds = ConvertTo-Json -InputObject @($layerRows.Id) -Compress } -CommandText @'
SELECT p.Id, p.LayerId, p.Name, p.Settings, p.Policies, p.ExecutionModes, p.VerificationChannel, p.UpdatedAt, p.UpdatedBy,
       (SELECT COUNT(*) FROM DefinitionProfile dp WHERE dp.ProfileId = p.Id) AS DefinitionCount
FROM Profile p
WHERE p.LayerId IN (SELECT value FROM json_each($LayerIds))
ORDER BY p.Name;
'@)
    }
    finally {
        $connection.Dispose()
    }

    foreach ($layerRow in $layerRows) {
        [pscustomobject]@{
            PSTypeName   = 'SqlWizard.ProfileLayer'
            Id           = $layerRow.Id
            CustomerId   = $layerRow.CustomerId
            CustomerName = $layerRow.CustomerName
            Name         = $layerRow.Name
            Position     = [int]$layerRow.Position
            Profiles     = @(foreach ($profileRow in $profileRows | Where-Object -Property LayerId -EQ $layerRow.Id) {
                    [pscustomobject]@{
                        PSTypeName      = 'SqlWizard.Profile'
                        Id              = $profileRow.Id
                        LayerId         = $profileRow.LayerId
                        LayerName       = $layerRow.Name
                        CustomerId      = $layerRow.CustomerId
                        CustomerName    = $layerRow.CustomerName
                        Name            = $profileRow.Name
                        Settings        = & $readSettings $profileRow.Settings
                        Policies        = @(& $readPolicies $profileRow.Policies)
                        ExecutionModes  = & $readSettings $profileRow.ExecutionModes
                        VerificationChannel = [string]$profileRow.VerificationChannel
                        DefinitionCount = [int]$profileRow.DefinitionCount
                        UpdatedAt       = $profileRow.UpdatedAt
                        UpdatedBy       = $profileRow.UpdatedBy
                    }
                })
        }
    }
}
