function Get-SqlWizardBaselineProfile {
    <#
    .SYNOPSIS
        Returns the global baseline profile with its settings.

    .DESCRIPTION
        The baseline is the first and most general layer of the
        configuration merge: company standards that apply to every customer
        (spec Configuration layering). There is exactly one baseline row,
        seeded with no settings. It holds no customer data, so every caller
        of the app may read it; only an Administrator changes it with
        Set-SqlWizardBaselineProfile. Settings come back as a hashtable, the
        policy rules (Policies, plan P34) as a list of hashtables.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .EXAMPLE
        (Get-SqlWizardBaselineProfile -Context $context).Settings

        Returns the baseline settings, for example @{ checkAllocationUnit = $true }.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Settings, Policies, UpdatedAt, UpdatedBy FROM BaselineProfile WHERE Id = 1;'
    }
    finally {
        $connection.Dispose()
    }

    $settings = if ($row -and $row.Settings) { ConvertFrom-Json -InputObject $row.Settings -AsHashtable -Depth 32 } else { $null }
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.BaselineProfile'
        Settings   = if ($null -eq $settings) { @{} } else { $settings }
        Policies   = @(if ($row -and $row.Policies) { ConvertFrom-Json -InputObject $row.Policies -AsHashtable -Depth 32 | Where-Object -FilterScript { $null -ne $_ } })
        UpdatedAt  = $row.UpdatedAt
        UpdatedBy  = $row.UpdatedBy
    }
}
