function New-SqlWizardProfile {
    <#
    .SYNOPSIS
        Adds an environment profile to a customer, or a site profile to an environment profile.

    .DESCRIPTION
        Profiles hold the layered defaults between the baseline and the
        install definition: an environment profile such as Dev or Prod, and
        under it site profiles for a datacenter, domain, or network (spec
        Configuration layering). Only a caller with the PSU role
        Administrator may add profiles (phase 2 plan P16). The settings must
        pass Test-SqlWizardProfileSetting, the name must be unique within
        the customer for an environment and within the environment for a
        site, and a deactivated customer gets no new profiles.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext. Must hold the PSU role
        Administrator.

    .PARAMETER CustomerId
        Customer that receives the new environment profile.

    .PARAMETER EnvironmentProfileId
        Environment profile that receives the new site profile.

    .PARAMETER Name
        Profile name of 1 to 32 letters, digits, or hyphens, for example
        Prod or Frankfurt.

    .PARAMETER Settings
        Wizard answers the profile sets, for example
        @{ authenticationMode = 'Windows' }. Defaults to no settings.

    .PARAMETER MediaMode
        How the run host gives the nodes the install media, for an
        environment profile only: Copy (default) or CredSsp.

    .EXAMPLE
        New-SqlWizardProfile -Context $context -CustomerId $customer.Id -Name 'Prod' -Settings @{ authenticationMode = 'Windows' }

        Adds the environment profile Prod to the customer.

    .EXAMPLE
        New-SqlWizardProfile -Context $context -EnvironmentProfileId $prod.Id -Name 'Frankfurt'

        Adds the site profile Frankfurt under Prod.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Environment')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory, ParameterSetName = 'Environment')]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter(Mandatory, ParameterSetName = 'Site')]
        [ValidateNotNullOrEmpty()]
        [string]
        $EnvironmentProfileId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings = @{},

        [Parameter(ParameterSetName = 'Environment')]
        [ValidateSet('Copy', 'CredSsp')]
        [string]
        $MediaMode = 'Copy'
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can add profiles.')
    }
    $nameError = Test-SqlWizardValue -Kind ProfileName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new("Profile name: $nameError")
    }
    $settingErrors = @(Test-SqlWizardProfileSetting -Settings $Settings)
    if ($settingErrors.Count -gt 0) {
        throw [System.ArgumentException]::new("The profile settings are not valid: $(($settingErrors | ForEach-Object -Process { "$($_.Field): $($_.Message)" }) -join ' ')")
    }

    $isSite = $PSCmdlet.ParameterSetName -eq 'Site'
    $kind = if ($isSite) { 'site' } else { 'environment' }
    if (-not $PSCmdlet.ShouldProcess($Name, "Add $kind profile")) {
        return
    }

    $profileId = [guid]::NewGuid().ToString()
    $settingsJson = ConvertTo-Json -InputObject $Settings -Depth 32 -Compress
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $ownerCustomerId = $CustomerId
        if ($isSite) {
            $ownerCustomerId = Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $EnvironmentProfileId } -CommandText 'SELECT CustomerId FROM EnvironmentProfile WHERE Id = $Id;'
            if (-not $ownerCustomerId) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Environment profile '$EnvironmentProfileId' was not found.")
            }
        }
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $ownerCustomerId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$ownerCustomerId' was not found, or it is deactivated.")
        }

        $duplicateQuery = if ($isSite) {
            'SELECT COUNT(*) FROM SiteProfile WHERE EnvironmentProfileId = $ParentId AND Name = $Name;'
        }
        else {
            'SELECT COUNT(*) FROM EnvironmentProfile WHERE CustomerId = $ParentId AND Name = $Name;'
        }
        $parentId = if ($isSite) { $EnvironmentProfileId } else { $ownerCustomerId }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ ParentId = $parentId; Name = $Name } -CommandText $duplicateQuery) -gt 0) {
            throw [System.InvalidOperationException]::new("A $kind profile named $Name exists already. Choose another name.")
        }

        $now = [datetime]::UtcNow.ToString('o')
        if ($isSite) {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO SiteProfile (Id, EnvironmentProfileId, Name, Settings, UpdatedAt, UpdatedBy) VALUES ($Id, $ParentId, $Name, $Settings, $UpdatedAt, $UpdatedBy);' -Parameter @{
                Id        = $profileId
                ParentId  = $EnvironmentProfileId
                Name      = $Name
                Settings  = $settingsJson
                UpdatedAt = $now
                UpdatedBy = $Context.UserName
            }
        }
        else {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO EnvironmentProfile (Id, CustomerId, Name, Settings, MediaMode, UpdatedAt, UpdatedBy) VALUES ($Id, $CustomerId, $Name, $Settings, $MediaMode, $UpdatedAt, $UpdatedBy);' -Parameter @{
                Id         = $profileId
                CustomerId = $ownerCustomerId
                Name       = $Name
                Settings   = $settingsJson
                MediaMode  = $MediaMode
                UpdatedAt  = $now
                UpdatedBy  = $Context.UserName
            }
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added the $kind profile $Name for customer $ownerCustomerId." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $profileId; CustomerId = $ownerCustomerId; UserName = $Context.UserName }
    if ($isSite) {
        (Get-SqlWizardProfile -Context $Context -EnvironmentProfileId $EnvironmentProfileId).Sites | Where-Object -FilterScript { $_.Id -eq $profileId }
    }
    else {
        Get-SqlWizardProfile -Context $Context -EnvironmentProfileId $profileId
    }
}
