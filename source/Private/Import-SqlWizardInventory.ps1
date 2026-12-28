function Import-SqlWizardInventory {
    <#
    .SYNOPSIS
        Checks an uploaded inventory file of a package run and stores the inventory of its nodes.

    .DESCRIPTION
        Phase 2 WP17 (spec Node inventory, V1 to V4, plan P25, P55). The file
        passes the same checks as a check result (Test-SqlWizardResultFile,
        with the 24 hours), may be uploaded by the customer's Author and by
        anyone who sees a request of the definition, and must list only nodes
        of the package. A refused file changes nothing, and each check says
        why. An accepted file is stored with its nonce; each node gets a new
        inventory row unless PSU already holds a newer inventory of that node
        for the customer, which it keeps. Only names and versions are kept
        (V4): every text is cut to a fixed length and unknown fields are
        dropped. Returns Accepted, the checks, and per node whether it was
        stored and what changed against the inventory before.

    .PARAMETER Context
        Data context from New-SqlWizardDataContext.

    .PARAMETER Content
        Text of the uploaded inventory file, at most 1 MB.

    .PARAMETER FileName
        Name of the uploaded file, kept with the accepted upload.

    .PARAMETER Now
        Moment the checks use; defaults to the current UTC time.

    .EXAMPLE
        Import-SqlWizardInventory -Context $context -Content $text -FileName 'inventory-20261228-101530.json'

        Returns Accepted, the checks, and each node with its change.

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
        [AllowEmptyString()]
        [string]
        $Content,

        [Parameter()]
        [ValidateLength(1, 260)]
        [string]
        $FileName = 'inventory.json',

        [Parameter()]
        [datetime]
        $Now = [datetime]::UtcNow
    )

    $Now = $Now.ToUniversalTime()
    $test = Test-SqlWizardResultFile -Context $Context -Content $Content -Format 'SqlWizardInventory/1' -Now $Now
    $checks = $test.Checks
    $checks['Nodes'] = [pscustomobject]@{ Name = 'Nodes'; Label = 'Lists nodes of this package'; Passed = $null; Detail = '' }
    $result = [pscustomobject]@{
        PSTypeName     = 'SqlWizard.InventoryImport'
        Kind           = 'Inventory'
        Accepted       = $false
        FileName       = $FileName
        Checks         = @()
        CustomerId     = ''
        DefinitionName = $test.DefinitionName
        Version        = $test.Version
        ContentHash    = $test.ContentHash
        KeyId          = $test.KeyId
        ProfileName    = $test.ProfileName
        Collector      = $test.Collector
        CollectedAt    = $test.CollectedAt
        Nodes          = @()
    }
    $finish = {
        $result.Checks = @($checks.Values)
        if (-not $result.Accepted) {
            $failed = @($checks.Values | Where-Object -FilterScript { $_.Passed -eq $false } | ForEach-Object -Process { "$($_.Name): $($_.Detail)" })
            Write-PSFMessage -Level Warning -Message "Refused the inventory '$FileName' uploaded by $($Context.UserName): $($failed -join '; ')" -Tag 'Inventory', 'Denied' -Data @{ FileName = $FileName; UserName = $Context.UserName; ContentHash = $result.ContentHash }
        }
        $result
    }
    if ($test.Stopped) {
        return (& $finish)
    }
    $package = $test.Package
    $result.CustomerId = [string]$package.CustomerId

    # Names and versions only (V4): known fields, each text cut to a fixed length.
    $cut = {
        param ([object]$Value, [int]$Length)
        $text = if ($null -eq $Value) { '' } else { ([string]$Value).Trim() }
        if ($text.Length -gt $Length) { $text.Substring(0, $Length) } else { $text }
    }
    $toolNames = 'MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit'
    $entries = @(foreach ($item in @($test.Body['nodes'])) {
            if ($item -isnot [System.Collections.IDictionary]) {
                continue
            }
            $osBuild = 0
            $null = [int]::TryParse([string]$item['osBuild'], [ref]$osBuild)
            [ordered]@{
                computerName = & $cut $item['computerName'] 63
                os           = & $cut $item['os'] 200
                osBuild      = $osBuild
                ssms         = @(foreach ($ssms in @($item['ssms'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] } | Select-Object -First 8)) { [ordered]@{ version = & $cut $ssms['version'] 50 } })
                instances    = @(foreach ($instance in @($item['instances'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] } | Select-Object -First 50)) {
                        [ordered]@{
                            name    = & $cut $instance['name'] 128
                            build   = & $cut $instance['build'] 50
                            edition = & $cut $instance['edition'] 128
                            level   = & $cut $instance['level'] 50
                            tools   = @(foreach ($tool in @($instance['tools'] | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] -and [string]$_['name'] -cin $toolNames })) { [ordered]@{ name = [string]$tool['name']; version = & $cut $tool['version'] 50 } })
                            error   = & $cut $instance['error'] 500
                        }
                    })
                error        = & $cut $item['error'] 500
            }
        })

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $packageNodes = @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ VersionId = $package.DefinitionVersionId } -CommandText 'SELECT ComputerName FROM Node WHERE DefinitionVersionId = $VersionId;' | ForEach-Object -Process { [string]$_.ComputerName })
    }
    finally {
        $connection.Dispose()
    }
    $unknown = @($entries | Where-Object -FilterScript { -not $_['computerName'] -or $_['computerName'] -notin $packageNodes } | ForEach-Object -Process { if ($_['computerName']) { $_['computerName'] } else { '(no name)' } })
    $duplicates = @($entries | Group-Object -Property { ([string]$_['computerName']).ToUpperInvariant() } | Where-Object -Property Count -GT 1 | ForEach-Object -Process { $_.Group[0]['computerName'] })
    if ($entries.Count -eq 0) {
        $checks['Nodes'].Passed = $false
        $checks['Nodes'].Detail = 'The file lists no node.'
    }
    elseif ($unknown.Count -gt 0) {
        $checks['Nodes'].Passed = $false
        $checks['Nodes'].Detail = "$($package.DefinitionName) version $($package.Version) has no node named $($unknown -join ', ')."
    }
    elseif ($duplicates.Count -gt 0) {
        $checks['Nodes'].Passed = $false
        $checks['Nodes'].Detail = "The file lists $($duplicates -join ', ') more than once."
    }
    else {
        $checks['Nodes'].Passed = $true
        $checks['Nodes'].Detail = "$($entries.Count) node(s)"
    }

    if (@($checks.Values | Where-Object -FilterScript { $_.Passed -ne $true }).Count -gt 0) {
        return (& $finish)
    }

    # Accepted: store the upload and each node that has no newer inventory.
    $collectedAt = $test.CollectedAt
    $nowText = $Now.ToString('o')
    $collectedText = $collectedAt.ToString('o')
    $uploadId = [guid]::NewGuid().ToString()
    $nodes = [System.Collections.Generic.List[object]]::new()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $transaction = $connection.BeginTransaction()
        try {
            $stored = 0
            $rows = foreach ($entry in $entries) {
                $previous = @(Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -Parameter @{ CustomerId = $result.CustomerId; Name = $entry['computerName'] } -CommandText 'SELECT CollectedAt, Data FROM NodeInventory WHERE CustomerId = $CustomerId AND ComputerName = $Name ORDER BY CollectedAt DESC LIMIT 1;')
                $previousAt = if ($previous.Count -gt 0) { [datetime]::Parse($previous[0].CollectedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } else { $null }
                $newer = $previousAt -and $previousAt -ge $collectedAt
                $changes = [System.Collections.Generic.List[string]]::new()
                if ($newer) {
                    $changes.Add("PSU holds a newer inventory, collected $($previousAt.ToString('yyyy-MM-dd HH:mm')) UTC")
                }
                elseif (-not $previousAt) {
                    $changes.Add('New node')
                }
                else {
                    $before = ConvertFrom-Json -InputObject $previous[0].Data -AsHashtable -Depth 8
                    $beforeSsms = @($before['ssms'] | ForEach-Object -Process { [string]$_['version'] }) -join ', '
                    $afterSsms = @($entry['ssms'] | ForEach-Object -Process { [string]$_['version'] }) -join ', '
                    if ($beforeSsms -cne $afterSsms) {
                        $changes.Add("SSMS $(if ($beforeSsms) { $beforeSsms } else { 'none' }) $([char]0x2192) $(if ($afterSsms) { $afterSsms } else { 'none' })")
                    }
                    foreach ($instance in $entry['instances']) {
                        $old = @($before['instances'] | Where-Object -FilterScript { [string]$_['name'] -ceq $instance['name'] } | Select-Object -First 1)
                        if ($old.Count -eq 0) {
                            $changes.Add("New instance $($instance['name'])")
                        }
                        elseif ([string]$old[0]['build'] -cne $instance['build'] -and $instance['build']) {
                            $changes.Add("$($instance['name']) build $($old[0]['build']) $([char]0x2192) $($instance['build'])")
                        }
                    }
                    if ($changes.Count -eq 0) {
                        $changes.Add('No change')
                    }
                }
                if (-not $newer) {
                    $stored++
                }
                [pscustomobject]@{ Entry = $entry; Store = -not $newer; Change = $changes -join '; ' }
            }
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                Id           = $uploadId
                Nonce        = [string]$test.Body['nonce']
                CustomerId   = $result.CustomerId
                DefinitionId = $package.DefinitionId
                PackageId    = $package.Id
                KeyId        = $test.Key.KeyId
                Collector    = $result.Collector
                CollectedAt  = $collectedText
                UploadedAt   = $nowText
                UploadedBy   = $Context.UserName
                FileName     = $FileName
                NodeCount    = $entries.Count
                StoredCount  = $stored
            } -CommandText 'INSERT INTO InventoryUpload (Id, Nonce, CustomerId, DefinitionId, PackageId, KeyId, Collector, CollectedAt, UploadedAt, UploadedBy, FileName, NodeCount, StoredCount) VALUES ($Id, $Nonce, $CustomerId, $DefinitionId, $PackageId, $KeyId, $Collector, $CollectedAt, $UploadedAt, $UploadedBy, $FileName, $NodeCount, $StoredCount);'
            foreach ($row in @($rows)) {
                if ($row.Store) {
                    $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -Parameter @{
                        Id           = [guid]::NewGuid().ToString()
                        CustomerId   = $result.CustomerId
                        ComputerName = $row.Entry['computerName']
                        UploadId     = $uploadId
                        PackageId    = $package.Id
                        CollectedAt  = $collectedText
                        Data         = ConvertTo-Json -InputObject $row.Entry -Depth 8 -Compress
                    } -CommandText 'INSERT INTO NodeInventory (Id, CustomerId, ComputerName, UploadId, PackageId, CollectedAt, Data) VALUES ($Id, $CustomerId, $ComputerName, $UploadId, $PackageId, $CollectedAt, $Data);'
                }
                $nodes.Add([pscustomobject]@{
                        PSTypeName   = 'SqlWizard.InventoryImportNode'
                        ComputerName = $row.Entry['computerName']
                        Ssms         = @($row.Entry['ssms'] | ForEach-Object -Process { [string]$_['version'] })
                        Instances    = @($row.Entry['instances'] | ForEach-Object -Process { "$($_['name']) $($_['build'])".Trim() })
                        Error        = [string]$row.Entry['error']
                        Stored       = [bool]$row.Store
                        Change       = $row.Change
                    })
            }
            $transaction.Commit()
        }
        catch {
            $transaction.Rollback()
            throw
        }
        finally {
            $transaction.Dispose()
        }
    }
    finally {
        $connection.Dispose()
    }
    $result.Accepted = $true
    $result.Nodes = $nodes.ToArray()
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) uploaded the inventory '$FileName' of $($package.DefinitionName) version $($package.Version) (key $($test.Key.KeyId)): $(@($nodes | ForEach-Object -Process { "$($_.ComputerName) $($_.Change)" }) -join '; ')" -Tag 'Inventory', 'Audit' -Data @{ FileName = $FileName; UserName = $Context.UserName; PackageId = $package.Id; KeyId = $test.Key.KeyId }
    & $finish
}
