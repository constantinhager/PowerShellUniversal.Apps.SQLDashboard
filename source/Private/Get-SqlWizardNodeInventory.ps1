function Get-SqlWizardNodeInventory {
    <#
    .SYNOPSIS
        Returns the newest inventory of each node of the customers the caller may read.

    .DESCRIPTION
        Phase 2 WP17 (spec Node inventory, plan P55, P56). Reads the stored
        inventories of the customers the caller has a role for (spec A6): per
        customer and node the newest one, or with -History every inventory of
        the given node, newest first. Each node carries its SSMS flag against
        the version the customer requires today (its own version, else the
        global one, plan P26), not the one in the package, so raising
        the required version marks the same inventory older: NotCollected
        when the run could not reach the node, None without SSMS, OutOfSupport
        when an SSMS of an earlier major version is installed, Older below the
        required version, NotSet when no version is required, and Current
        otherwise. Stale tells that the inventory was collected more than the
        days of the setting SqlInstallWizard.Inventory.StaleDays ago (30 by
        default, plan P58). NeedsAttention is set for NotCollected,
        OutOfSupport, Older, and a stale inventory. A customer the caller
        cannot read gives no rows.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        Only this customer; all customers the caller may read when omitted.

    .PARAMETER ComputerName
        Only the node with this computer name, case ignored.

    .PARAMETER History
        Returns every stored inventory of the node instead of the newest only.

    .PARAMETER Now
        The time the age of an inventory is measured against; the current
        time by default.

    .EXAMPLE
        Get-SqlWizardNodeInventory -Context $context -CustomerId $customer.Id | Where-Object -Property NeedsAttention

        Returns the nodes of the customer that need attention.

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
        $ComputerName,

        [Parameter()]
        [switch]
        $History,

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }
        $rows = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{
                Allowed      = ConvertTo-Json -InputObject @($access.Keys) -Compress
                CustomerId   = if ($CustomerId) { $CustomerId } else { $null }
                ComputerName = if ($ComputerName) { $ComputerName } else { $null }
                History      = [int][bool]$History
            } -CommandText @'
SELECT n.Id, n.CustomerId, c.Name AS CustomerName, c.SsmsVersion AS CustomerSsms, n.ComputerName, n.CollectedAt, n.Data,
       u.UploadedAt, u.UploadedBy, u.Collector, u.KeyId, d.Name AS DefinitionName, v.Version
FROM NodeInventory n
JOIN Customer c ON c.Id = n.CustomerId
JOIN InventoryUpload u ON u.Id = n.UploadId
JOIN Package p ON p.Id = n.PackageId
JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId
JOIN InstallDefinition d ON d.Id = v.DefinitionId
WHERE n.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($CustomerId IS NULL OR n.CustomerId = $CustomerId)
  AND ($ComputerName IS NULL OR n.ComputerName = $ComputerName)
  AND ($History = 1 OR n.CollectedAt = (SELECT MAX(x.CollectedAt) FROM NodeInventory x WHERE x.CustomerId = n.CustomerId AND x.ComputerName = n.ComputerName))
ORDER BY c.Name, n.ComputerName COLLATE NOCASE, n.CollectedAt DESC;
'@)
    }
    finally {
        $connection.Dispose()
    }

    $requirement = Get-SqlWizardSoftwareRequirement -Context $Context -Name SSMS
    $globalVersion = if ($requirement) { [string]$requirement.Version } else { '' }
    $staleDays = [int](Get-PSFConfigValue -FullName 'SqlInstallWizard.Inventory.StaleDays' -Fallback 30)
    $nowUtc = $Now.ToUniversalTime()
    foreach ($row in $rows) {
        # The customer's own version wins over the global one (plan P26).
        $requiredText = if ($row.CustomerSsms -and $row.CustomerSsms -isnot [System.DBNull]) { [string]$row.CustomerSsms } else { $globalVersion }
        $required = $null
        $hasRequired = $requiredText -and [version]::TryParse($requiredText, [ref]$required)
        # Microsoft supports only the newest major version of SSMS; 22 until a version is required.
        $supportedMajor = if ($hasRequired) { $required.Major } else { 22 }
        $collectedAt = [datetime]::Parse($row.CollectedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
        $ageDays = [int][math]::Floor(($nowUtc - $collectedAt).TotalDays)
        $stale = $ageDays -gt $staleDays
        $data = ConvertFrom-Json -InputObject $row.Data -AsHashtable -Depth 8
        $ssms = @(foreach ($item in @($data['ssms'])) {
                $parsed = $null
                if ([version]::TryParse([string]$item['version'], [ref]$parsed)) { $parsed }
            })
        $newest = $ssms | Sort-Object -Descending | Select-Object -First 1
        $flag = if ([string]$data['error']) { 'NotCollected' }
        elseif ($ssms.Count -eq 0) { 'None' }
        elseif (@($ssms | Where-Object -FilterScript { $_.Major -lt $supportedMajor }).Count -gt 0) { 'OutOfSupport' }
        elseif (-not $hasRequired) { 'NotSet' }
        elseif ($newest -lt $required) { 'Older' }
        else { 'Current' }
        $flagText = switch ($flag) {
            'NotCollected' { 'Not collected' }
            'None' { 'No SSMS' }
            'OutOfSupport' { 'Out of support' }
            'NotSet' { 'No required version' }
            'Older' { "Older than $required" }
            default { 'Current' }
        }
        [pscustomobject]@{
            PSTypeName      = 'SqlWizard.NodeInventory'
            Id              = [string]$row.Id
            CustomerId      = [string]$row.CustomerId
            CustomerName    = [string]$row.CustomerName
            ComputerName    = [string]$row.ComputerName
            CollectedAt     = $collectedAt
            DefinitionName  = [string]$row.DefinitionName
            Version         = [int]$row.Version
            Collector       = [string]$row.Collector
            UploadedBy      = [string]$row.UploadedBy
            UploadedAt      = [datetime]::Parse($row.UploadedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
            KeyId           = [string]$row.KeyId
            Os              = [string]$data['os']
            OsBuild         = [int]$data['osBuild']
            Ssms            = [string[]]@($ssms | Sort-Object -Descending | ForEach-Object -Process { $_.ToString() })
            Instances       = @(foreach ($instance in @($data['instances'])) {
                    [pscustomobject]@{
                        Name    = [string]$instance['name']
                        Build   = [string]$instance['build']
                        Edition = [string]$instance['edition']
                        Level   = [string]$instance['level']
                        Tools   = @(foreach ($tool in @($instance['tools'])) { [pscustomobject]@{ Name = [string]$tool['name']; Version = [string]$tool['version'] } })
                        Error   = [string]$instance['error']
                    }
                })
            Error           = [string]$data['error']
            RequiredSsms    = if ($hasRequired) { $required.ToString() } else { '' }
            SsmsFlag        = $flag
            SsmsFlagText    = $flagText
            RequiredSource  = if ($row.CustomerSsms -and $row.CustomerSsms -isnot [System.DBNull]) { 'Own' } elseif ($globalVersion) { 'Global' } else { '' }
            AgeDays         = $ageDays
            Stale           = $stale
            StaleText       = if ($stale) { "Not refreshed for $ageDays days" } else { '' }
            NeedsAttention  = $stale -or $flag -cin 'NotCollected', 'OutOfSupport', 'Older'
        }
    }
}
