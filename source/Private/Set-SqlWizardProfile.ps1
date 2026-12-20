function Set-SqlWizardProfile {
    <#
    .SYNOPSIS
        Renames a profile or replaces its settings.

    .DESCRIPTION
        Changes the name of a profile, its settings, or both, and records who
        changed it and when (phase 2 plan P16, P33). The settings replace the
        old ones as a whole and must pass Test-SqlWizardProfileSetting. The
        name stays unique within the profile's layer. Definitions get the new
        values with their next saved version; saved versions keep what they
        were saved with. Needs the customer's Admin role or the PSU role
        Administrator (plan P30).

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Id
        ID of the profile to rename or to change.

    .PARAMETER Name
        New name of the profile.

    .PARAMETER Settings
        New settings of the profile by answer name; they replace the old ones.

    .EXAMPLE
        Set-SqlWizardProfile -Context $context -Id $profile.Id -Settings @{ maxDop = 8 }

        Replaces the profile's settings.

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
        $Id,

        [Parameter()]
        [string]
        $Name,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings
    )

    if ($PSBoundParameters.ContainsKey('Name')) {
        $Name = $Name.Trim()
        $nameError = Test-SqlWizardValue -Kind ProfileName -Value $Name
        if ($nameError) {
            throw [System.ArgumentException]::new("Profile name: $nameError")
        }
    }
    if ($PSBoundParameters.ContainsKey('Settings')) {
        $settingErrors = @(Test-SqlWizardProfileSetting -Settings $Settings)
        if ($settingErrors.Count -gt 0) {
            throw [System.ArgumentException]::new("The profile settings are not valid: $(($settingErrors | ForEach-Object -Process { "$($_.Field): $($_.Message)" }) -join ' ')")
        }
    }
    if (-not $PSCmdlet.ShouldProcess($Id, 'Change profile')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT p.Id, p.Name, p.LayerId, l.CustomerId FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = $Id;'
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile '$Id' was not found, or its customer is deactivated.")
        }

        $assignments = [System.Collections.Generic.List[string]]::new()
        $queryParameters = @{ Id = $Id; UpdatedAt = [datetime]::UtcNow.ToString('o'); UpdatedBy = $Context.UserName }
        if ($PSBoundParameters.ContainsKey('Name')) {
            $duplicates = Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ LayerId = $row.LayerId; Name = $Name; Id = $Id } -CommandText 'SELECT COUNT(*) FROM Profile WHERE LayerId = $LayerId AND Name = $Name AND Id <> $Id;'
            if ([int]$duplicates -gt 0) {
                throw [System.InvalidOperationException]::new("The layer has a profile named $Name already. Choose another name.")
            }
            $assignments.Add('Name = $Name')
            $queryParameters['Name'] = $Name
        }
        if ($PSBoundParameters.ContainsKey('Settings')) {
            $assignments.Add('Settings = $Settings')
            $queryParameters['Settings'] = ConvertTo-Json -InputObject $Settings -Depth 32 -Compress
        }
        if ($assignments.Count -gt 0) {
            $assignments.Add('UpdatedAt = $UpdatedAt')
            $assignments.Add('UpdatedBy = $UpdatedBy')
            # Column names come from this function only; every value is a parameter.
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter $queryParameters -CommandText "UPDATE Profile SET $($assignments -join ', ') WHERE Id = `$Id;"
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) changed the profile $($row.Name)." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $Id; CustomerId = $row.CustomerId; Changed = @($PSBoundParameters.Keys | Where-Object -FilterScript { $_ -in 'Name', 'Settings' }); UserName = $Context.UserName }
    Get-SqlWizardProfile -Context $Context -Id $Id
}
