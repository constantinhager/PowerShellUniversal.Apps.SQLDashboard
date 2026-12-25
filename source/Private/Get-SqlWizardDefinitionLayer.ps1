function Get-SqlWizardDefinitionLayer {
    <#
    .SYNOPSIS
        Returns the baseline and the chosen profiles of an install definition.

    .DESCRIPTION
        Reads the current settings of the global baseline profile and of the
        chosen profiles of the customer, at most one per profile layer, in
        the order of the layers (phase 2 plan P33). The result feeds
        Merge-SqlWizardConfiguration for the caller's draft and becomes the
        copy a saved version keeps (Save-SqlWizardDefinitionVersion), so a
        package never reads profiles that changed later. The policies of the
        baseline (BaselinePolicies) and of each profile (Policies) come along
        as stored; they are always the current ones (plan P34) and are not
        part of a version's copy. Each profile carries
        the label the merge records as the origin of its values, for example
        Environment Prod, and its execution modes per owner team (plan P43),
        which the version's copy keeps too. A profile ID that is not a profile of the customer
        (one removed since it was chosen), or a second one in the same layer,
        is left out and listed in Ignored. The caller's access to the
        definition must be checked before; this function reads profile data
        only.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; its database path is used.

    .PARAMETER CustomerId
        ID of the customer whose profiles may be chosen.

    .PARAMETER ProfileId
        IDs of the chosen profiles, in any order; none applies the baseline only.

    .EXAMPLE
        $layers = Get-SqlWizardDefinitionLayer -Context $context -CustomerId $definition.CustomerId -ProfileId $prod.Id, $erp.Id

        Returns Baseline, Profiles in layer order, and Ignored for the merge.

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
        $CustomerId,

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [string[]]
        $ProfileId = @()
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
    $chosen = @($ProfileId | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) })

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $baselineRow = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Settings, Policies FROM BaselineProfile WHERE Id = 1;'
        $profileRows = @(if ($chosen.Count -gt 0) {
                Invoke-SqlWizardQuery -Connection $connection -Parameter @{ CustomerId = $CustomerId; Chosen = (ConvertTo-Json -InputObject $chosen -Compress) } -CommandText @'
SELECT l.Id AS LayerId, l.Name AS LayerName, p.Id AS ProfileId, p.Name AS ProfileName, p.Settings, p.Policies, p.ExecutionModes
FROM Profile p
JOIN ProfileLayer l ON l.Id = p.LayerId
WHERE l.CustomerId = $CustomerId AND p.Id IN (SELECT value FROM json_each($Chosen))
ORDER BY l.Position;
'@
            })
    }
    finally {
        $connection.Dispose()
    }

    # The first chosen profile of a layer counts; a second one in the same layer is ignored.
    $usedLayers = @{}
    foreach ($id in $chosen) {
        $row = $profileRows | Where-Object -FilterScript { $_.ProfileId -eq $id } | Select-Object -First 1
        if ($row -and -not $usedLayers.ContainsKey($row.LayerId)) {
            $usedLayers[$row.LayerId] = $id
        }
    }
    $profiles = @(foreach ($row in $profileRows) {
            if ($usedLayers[$row.LayerId] -eq $row.ProfileId) {
                [pscustomobject]@{
                    LayerId        = $row.LayerId
                    LayerName      = $row.LayerName
                    ProfileId      = $row.ProfileId
                    ProfileName    = $row.ProfileName
                    Origin         = "$($row.LayerName) $($row.ProfileName)"
                    Settings       = & $readSettings $row.Settings
                    Policies       = @(& $readPolicies $row.Policies)
                    ExecutionModes = & $readSettings $row.ExecutionModes
                }
            }
        })

    [pscustomobject]@{
        PSTypeName       = 'SqlWizard.DefinitionLayer'
        Baseline         = if ($baselineRow) { & $readSettings $baselineRow.Settings } else { @{} }
        BaselinePolicies = @(if ($baselineRow) { & $readPolicies $baselineRow.Policies })
        Profiles         = $profiles
        Ignored          = @($chosen | Where-Object -FilterScript { $_ -notin @($usedLayers.Values) })
    }
}
