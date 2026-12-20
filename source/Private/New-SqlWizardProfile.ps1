function New-SqlWizardProfile {
    <#
    .SYNOPSIS
        Adds a profile to a profile layer of a customer.

    .DESCRIPTION
        Adds a profile, such as Prod in the layer Environment or ERP in the
        layer Application (phase 2 plan P33). The name follows the rule for
        profile names and is unique within its layer. The settings must pass
        Test-SqlWizardProfileSetting, the wizard's check of the answers of the
        same name; every layer offers every setting. Needs the customer's
        Admin role or the PSU role Administrator (plan P30); for a layer the
        caller cannot administer the error is the same as for an unknown one.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER LayerId
        ID of the layer that gets the profile.

    .PARAMETER Name
        Name of the profile, for example Prod.

    .PARAMETER Settings
        Settings of the profile by answer name. Empty by default.

    .EXAMPLE
        New-SqlWizardProfile -Context $context -LayerId $layer.Id -Name 'Prod' -Settings @{ tcpPort = 1500 }

        Adds the profile Prod with a TCP port.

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
        $LayerId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Collections.IDictionary]
        $Settings = @{}
    )

    $Name = $Name.Trim()
    $nameError = Test-SqlWizardValue -Kind ProfileName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new("Profile name: $nameError")
    }
    $settingErrors = @(Test-SqlWizardProfileSetting -Settings $Settings)
    if ($settingErrors.Count -gt 0) {
        throw [System.ArgumentException]::new("The profile settings are not valid: $(($settingErrors | ForEach-Object -Process { "$($_.Field): $($_.Message)" }) -join ' ')")
    }
    if (-not $PSCmdlet.ShouldProcess($Name, 'Add profile')) {
        return
    }

    $profileId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $layer = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $LayerId } -CommandText 'SELECT Id, CustomerId, Name FROM ProfileLayer WHERE Id = $Id;'
        if (-not $layer -or -not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $layer.CustomerId -Permission Admin)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Profile layer '$LayerId' was not found, or its customer is deactivated.")
        }
        if ([int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ LayerId = $LayerId; Name = $Name } -CommandText 'SELECT COUNT(*) FROM Profile WHERE LayerId = $LayerId AND Name = $Name;') -gt 0) {
            throw [System.InvalidOperationException]::new("The layer $($layer.Name) has a profile named $Name already. Choose another name.")
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO Profile (Id, LayerId, Name, Settings, UpdatedAt, UpdatedBy) VALUES ($Id, $LayerId, $Name, $Settings, $UpdatedAt, $UpdatedBy);' -Parameter @{
            Id        = $profileId
            LayerId   = $LayerId
            Name      = $Name
            Settings  = ConvertTo-Json -InputObject $Settings -Depth 32 -Compress
            UpdatedAt = [datetime]::UtcNow.ToString('o')
            UpdatedBy = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) added the profile $Name to the layer $($layer.Name) of customer $($layer.CustomerId)." -Tag 'Profile', 'Audit' -Data @{ ProfileId = $profileId; LayerId = $LayerId; CustomerId = $layer.CustomerId; UserName = $Context.UserName }
    Get-SqlWizardProfile -Context $Context -Id $profileId
}
