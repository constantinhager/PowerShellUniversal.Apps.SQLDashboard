function Set-SqlWizardProfile {
    <#
    .SYNOPSIS
        Renames a profile or replaces its settings.

    .DESCRIPTION
        Changes the name of a profile, its settings, its policy rules, or
        several of them, and records who changed it and when (phase 2 plan
        P16, P33, P34). The settings replace the old ones as a whole and must
        pass Test-SqlWizardProfileSetting; the rules replace the old ones and
        must pass Test-SqlWizardPolicyRule. A Lock always keeps the value the
        profile sets: new settings without new rules update the value of each
        Lock and drop a Lock whose setting is no longer set. The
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

    .PARAMETER Policy
        New policy rules of the profile (setting, type, and min, max, or
        values, plus an optional reason); they replace the old ones.

    .PARAMETER ExecutionMode
        New execution modes per owner team (phase 2 plan P43), for example
        @{ AD = 'Handoff' }; they replace the old ones. Each key must be an
        owner team of the customer, each value Execute, Verify, or Handoff;
        an empty value leaves the team not set.

    .PARAMETER VerificationChannel
        Verification channel the profile sets (phase 2 plan P51): Manual or
        Direct; an empty value leaves the channel to the other profiles.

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
        $Settings,

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [System.Object[]]
        $Policy,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $ExecutionMode,

        [Parameter()]
        [AllowEmptyString()]
        [ValidateSet('', 'Manual', 'Direct')]
        [string]
        $VerificationChannel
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
        $row = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT p.Id, p.Name, p.LayerId, p.Settings, p.Policies, l.CustomerId FROM Profile p JOIN ProfileLayer l ON l.Id = p.LayerId WHERE p.Id = $Id;'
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
        if ($PSBoundParameters.ContainsKey('Settings') -or $PSBoundParameters.ContainsKey('Policy')) {
            # A Lock keeps the value the profile sets, so rules are written again whenever settings change (plan P34).
            $newSettings = if ($PSBoundParameters.ContainsKey('Settings')) { $Settings } else { ConvertFrom-Json -InputObject $row.Settings -AsHashtable -Depth 32 }
            if ($null -eq $newSettings) {
                $newSettings = @{}
            }
            if ($PSBoundParameters.ContainsKey('Policy')) {
                $ruleErrors = @(Test-SqlWizardPolicyRule -Policy $Policy -Settings $newSettings)
                if ($ruleErrors.Count -gt 0) {
                    throw [System.ArgumentException]::new("The profile rules are not valid: $(($ruleErrors | ForEach-Object -Process { "$($_.Field): $($_.Message)" }) -join ' ')")
                }
                $rules = @(ConvertTo-SqlWizardPolicyRule -Policy $Policy -Settings $newSettings)
            }
            else {
                $stored = @(if ($row.Policies) { ConvertFrom-Json -InputObject $row.Policies -AsHashtable -Depth 32 | Where-Object -FilterScript { $null -ne $_ } })
                $rules = @(ConvertTo-SqlWizardPolicyRule -Policy $stored -Settings $newSettings -DropUnsetLock)
            }
            $assignments.Add('Policies = $Policies')
            $queryParameters['Policies'] = ConvertTo-Json -InputObject @($rules) -Depth 32 -Compress
        }
        if ($PSBoundParameters.ContainsKey('ExecutionMode')) {
            $teamNames = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ CustomerId = $row.CustomerId } -CommandText 'SELECT Name FROM OwnerTeam WHERE CustomerId = $CustomerId;' | ForEach-Object -Process { [string]$_.Name })
            $modes = [ordered]@{}
            foreach ($team in @($ExecutionMode.Keys | Sort-Object)) {
                $mode = [string]$ExecutionMode[$team]
                if ([string]::IsNullOrWhiteSpace($mode)) {
                    continue
                }
                $teamName = $teamNames | Where-Object -FilterScript { $_ -eq [string]$team } | Select-Object -First 1
                if (-not $teamName) {
                    throw [System.ArgumentException]::new("Execution modes: $team is not an owner team of the customer. Add it on the card Owner teams first.")
                }
                if ($mode -notin 'Execute', 'Verify', 'Handoff') {
                    throw [System.ArgumentException]::new("Execution modes: $mode is not a mode for $teamName. Use Execute, Verify, or Handoff.")
                }
                $modes[$teamName] = (Get-Culture).TextInfo.ToTitleCase($mode.ToLowerInvariant())
            }
            $assignments.Add('ExecutionModes = $ExecutionModes')
            $queryParameters['ExecutionModes'] = ConvertTo-Json -InputObject $modes -Compress
        }
        if ($PSBoundParameters.ContainsKey('VerificationChannel')) {
            $assignments.Add('VerificationChannel = $VerificationChannel')
            $queryParameters['VerificationChannel'] = if ($VerificationChannel) { (Get-Culture).TextInfo.ToTitleCase($VerificationChannel.ToLowerInvariant()) } else { $null }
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

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) changed the profile $($row.Name)." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $Id; CustomerId = $row.CustomerId; Changed = @($PSBoundParameters.Keys | Where-Object -FilterScript { $_ -in 'Name', 'Settings', 'Policy', 'ExecutionMode', 'VerificationChannel' }); UserName = $Context.UserName }
    Get-SqlWizardProfile -Context $Context -Id $Id
}
