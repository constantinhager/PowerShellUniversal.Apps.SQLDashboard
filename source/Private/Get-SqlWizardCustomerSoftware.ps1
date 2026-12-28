function Get-SqlWizardCustomerSoftware {
    <#
    .SYNOPSIS
        Returns the software values of the customers the caller sees.

    .DESCRIPTION
        For each customer the caller has a role for (every customer for a
        PSU Administrator): who manages its software (MSP or Customer, plan
        P31), the SSMS version it requires (its own version, or the global one
        when it has none, plan P26), its SSMS layout share, and per community
        tool the archive its packages carry: its own archive when it keeps
        one, else the MSP's (plan P57). CanEdit tells whether the caller may
        change the values: a PSU Administrator for every customer, and for a
        customer that manages its software also a member of its Admin role.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; decides which customers
        are returned and whether the caller may edit them.

    .PARAMETER CustomerId
        Only this customer; nothing is returned for a customer the caller has
        no role for, the same as for an unknown ID.

    .PARAMETER ToolArchivePath
        Tool archive folder of the MSP; by default the setting
        SqlInstallWizard.ToolArchive.Path.

    .PARAMETER SkipArchives
        Leaves the archives out, which reads no files: for the menu and other
        callers that need the versions and the editor only.

    .EXAMPLE
        Get-SqlWizardCustomerSoftware -Context $context -CustomerId $customer.Id

        Returns the software values of one customer.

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
        [ValidateNotNullOrEmpty()]
        [string]
        $ToolArchivePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'),

        [Parameter()]
        [switch]
        $SkipArchives
    )

    $customerParameters = @{ Context = $Context; IncludeDeactivated = $true }
    if ($PSBoundParameters.ContainsKey('CustomerId')) {
        $customerParameters['Id'] = $CustomerId
    }
    $customers = @(Get-SqlWizardCustomer @customerParameters)
    if ($customers.Count -eq 0) {
        return
    }

    $requirement = Get-SqlWizardSoftwareRequirement -Context $Context -Name 'SSMS'
    $globalSsms = if ($requirement) { [string]$requirement.Version } else { '' }
    # The customer's Admin role edits a customer that manages its software; the Administrator role does not count there.
    $roleAdministered = @{}
    if (@($customers | Where-Object -Property SoftwareManagedBy -EQ 'Customer').Count -gt 0) {
        $roleContext = New-SqlWizardDataContext -UserName $Context.UserName -Role @($Context.Roles | Where-Object -FilterScript { $_ -ne 'Administrator' }) -DatabasePath $Context.DatabasePath
        foreach ($roleCustomer in Get-SqlWizardCustomer -Context $roleContext) {
            if ($roleCustomer.CanAdminister) {
                $roleAdministered[$roleCustomer.Id] = $true
            }
        }
    }
    $mspArchives = if ($SkipArchives) { @() } else { @(Get-SqlWizardToolArchive -Path $ToolArchivePath) }

    foreach ($customer in $customers) {
        $managedBy = if ($customer.SoftwareManagedBy) { [string]$customer.SoftwareManagedBy } else { 'MSP' }
        $ownSsms = [string]$customer.SsmsVersion
        $archives = @(if (-not $SkipArchives) {
                $ownArchives = @(Get-SqlWizardToolArchive -Path (Get-SqlWizardCustomerToolArchivePath -CustomerId $customer.Id -Path $ToolArchivePath))
                foreach ($mspArchive in $mspArchives) {
                    $ownArchive = $ownArchives | Where-Object -Property Name -EQ $mspArchive.Name
                    $used = if ($ownArchive.Present) { $ownArchive } else { $mspArchive }
                    [pscustomobject]@{
                        PSTypeName = 'SqlWizard.CustomerToolArchive'
                        Name       = $used.Name
                        Label      = $used.Label
                        SourceUrl  = $used.SourceUrl
                        Repository = $used.Repository
                        Source     = if ($ownArchive.Present) { 'Own' } else { 'MSP' }
                        FilePath   = $used.FilePath
                        Present    = $used.Present
                        SizeKB     = $used.SizeKB
                        Updated    = $used.Updated
                        Sha256     = $used.Sha256
                        Commit     = $used.Commit
                    }
                }
            })
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.CustomerSoftware'
            CustomerId    = $customer.Id
            CustomerName  = $customer.Name
            Status        = $customer.Status
            ManagedBy     = $managedBy
            CanEdit       = [bool]$Context.IsAdministrator -or ($managedBy -eq 'Customer' -and $roleAdministered.ContainsKey($customer.Id))
            SsmsVersion   = $ownSsms
            SsmsChangedAt = if ($ownSsms -and $customer.SsmsVersionChangedAt) { [datetime]::Parse([string]$customer.SsmsVersionChangedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } else { $null }
            SsmsChangedBy = if ($ownSsms) { [string]$customer.SsmsVersionChangedBy } else { '' }
            GlobalSsms    = $globalSsms
            RequiredSsms  = if ($ownSsms) { $ownSsms } else { $globalSsms }
            SsmsSource    = if ($ownSsms) { 'Own' } elseif ($globalSsms) { 'Global' } else { '' }
            LayoutPath    = [string]$customer.SsmsLayoutPath
            Archives      = $archives
        }
    }
}
