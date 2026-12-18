function Set-SqlWizardProfile {
    <#
    .SYNOPSIS
        Renames an environment or site profile, or changes its settings or media mode.

    .DESCRIPTION
        Changes only what the call names: the name, the settings (replaced
        as a whole), and for an environment profile the media mode. Only a
        caller with the PSU role Administrator may change profiles (phase 2
        plan P16). The settings must pass Test-SqlWizardProfileSetting, a new
        name must be unique within the customer or environment, and the
        profiles of a deactivated customer stay unchanged. Definitions that
        use the profile merge the new settings into their next version;
        saved versions keep the configuration they were saved with.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER Kind
        Kind of profile to change: Environment or Site.

    .PARAMETER Id
        Id of the environment or site profile to change.

    .PARAMETER Name
        New profile name of 1 to 32 letters, digits, or hyphens.

    .PARAMETER Settings
        New wizard answers of the profile; they replace the old settings as
        a whole, and an empty dictionary removes every setting.

    .PARAMETER MediaMode
        New media mode of an environment profile: Copy or CredSsp.

    .EXAMPLE
        Set-SqlWizardProfile -Context $context -Kind Environment -Id $prod.Id -Settings @{ authenticationMode = 'Windows'; maxDop = 8 }

        Replaces the settings of the environment profile.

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
        [ValidateSet('Environment', 'Site')]
        [string]
        $Kind,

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
        [ValidateSet('Copy', 'CredSsp')]
        [string]
        $MediaMode
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change profiles.')
    }
    if ($PSBoundParameters.ContainsKey('MediaMode') -and $Kind -ne 'Environment') {
        throw [System.ArgumentException]::new('Only an environment profile has a media mode.')
    }
    if ($PSBoundParameters.ContainsKey('Name')) {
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

    $table = "$($Kind)Profile"
    if (-not $PSCmdlet.ShouldProcess($Id, "Change $($Kind.ToLowerInvariant()) profile")) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $row = if ($Kind -eq 'Site') {
            Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT s.Id, s.Name, s.EnvironmentProfileId AS ParentId, e.CustomerId FROM SiteProfile s JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId WHERE s.Id = $Id;'
        }
        else {
            Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $Id } -CommandText 'SELECT Id, Name, CustomerId AS ParentId, CustomerId FROM EnvironmentProfile WHERE Id = $Id;'
        }
        if (-not $row -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $row.CustomerId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("$Kind profile '$Id' was not found, or its customer is deactivated.")
        }

        $assignments = [System.Collections.Generic.List[string]]::new()
        $queryParameters = @{ Id = $Id; UpdatedAt = [datetime]::UtcNow.ToString('o'); UpdatedBy = $Context.UserName }
        if ($PSBoundParameters.ContainsKey('Name')) {
            $parentColumn = if ($Kind -eq 'Site') { 'EnvironmentProfileId' } else { 'CustomerId' }
            $duplicates = Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ ParentId = $row.ParentId; Name = $Name; Id = $Id } -CommandText "SELECT COUNT(*) FROM $table WHERE $parentColumn = `$ParentId AND Name = `$Name AND Id <> `$Id;"
            if ([int]$duplicates -gt 0) {
                throw [System.InvalidOperationException]::new("A $($Kind.ToLowerInvariant()) profile named $Name exists already. Choose another name.")
            }
            $assignments.Add('Name = $Name')
            $queryParameters['Name'] = $Name
        }
        if ($PSBoundParameters.ContainsKey('Settings')) {
            $assignments.Add('Settings = $Settings')
            $queryParameters['Settings'] = ConvertTo-Json -InputObject $Settings -Depth 32 -Compress
        }
        if ($PSBoundParameters.ContainsKey('MediaMode')) {
            $assignments.Add('MediaMode = $MediaMode')
            $queryParameters['MediaMode'] = $MediaMode
        }
        if ($assignments.Count -gt 0) {
            $assignments.Add('UpdatedAt = $UpdatedAt')
            $assignments.Add('UpdatedBy = $UpdatedBy')
            # Column names come from this function only; every value is a parameter.
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter $queryParameters -CommandText "UPDATE $table SET $($assignments -join ', ') WHERE Id = `$Id;"
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) changed the $($Kind.ToLowerInvariant()) profile $($row.Name)." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $Id; CustomerId = $row.CustomerId; Changed = @($PSBoundParameters.Keys | Where-Object -FilterScript { $_ -in 'Name', 'Settings', 'MediaMode' }); UserName = $Context.UserName }
    if ($Kind -eq 'Site') {
        (Get-SqlWizardProfile -Context $Context -EnvironmentProfileId $row.ParentId).Sites | Where-Object -FilterScript { $_.Id -eq $Id }
    }
    else {
        Get-SqlWizardProfile -Context $Context -EnvironmentProfileId $Id
    }
}
