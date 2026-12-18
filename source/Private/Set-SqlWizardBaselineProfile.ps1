function Set-SqlWizardBaselineProfile {
    <#
    .SYNOPSIS
        Replaces the settings of the global baseline profile.

    .DESCRIPTION
        The baseline holds the company standards that every customer's
        definitions start from; environment, site, definition, and node
        layers override it (spec Configuration layering). Only a caller with
        the PSU role Administrator may change it (phase 2 plan P16). The new
        settings replace the old ones as a whole and must pass
        Test-SqlWizardProfileSetting. Saved definition versions keep the
        configuration they were saved with; the next version merges the new
        baseline.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Settings
        Wizard answers of the baseline, for example
        @{ checkAllocationUnit = $true; errorLogCount = 30 }; an empty
        dictionary removes every setting.

    .EXAMPLE
        Set-SqlWizardBaselineProfile -Context $context -Settings @{ errorLogCount = 30 }

        Every definition keeps 30 error logs unless a later layer says otherwise.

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
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the baseline profile.')
    }
    $settingErrors = @(Test-SqlWizardProfileSetting -Settings $Settings)
    if ($settingErrors.Count -gt 0) {
        throw [System.ArgumentException]::new("The baseline settings are not valid: $(($settingErrors | ForEach-Object -Process { "$($_.Field): $($_.Message)" }) -join ' ')")
    }
    if (-not $PSCmdlet.ShouldProcess('Baseline profile', 'Replace the settings')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'UPDATE BaselineProfile SET Settings = $Settings, UpdatedAt = $UpdatedAt, UpdatedBy = $UpdatedBy WHERE Id = 1;' -Parameter @{
            Settings  = ConvertTo-Json -InputObject $Settings -Depth 32 -Compress
            UpdatedAt = [datetime]::UtcNow.ToString('o')
            UpdatedBy = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) changed the baseline profile." -Tag 'Profile', 'Audit' -Data @{ Settings = @($Settings.Keys); UserName = $Context.UserName }
    Get-SqlWizardBaselineProfile -Context $Context
}
