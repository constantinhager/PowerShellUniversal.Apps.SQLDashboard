function Get-SqlWizardReviewSection {
    <#
    .SYNOPSIS
        Groups the effective settings of every node by wizard step for step 10.

    .DESCRIPTION
        Returns one section per wizard step that has settings, in step order,
        each with the step number, its title, and one row per setting. A row
        has the label the wizard page uses, the text of the value per node
        (from Format-SqlWizardSettingValue), the layer it comes from per node,
        and Same, which is true when every node has the same text and layer,
        so the page can show the value once. Step 1 also lists the topology
        and each node's memory and logical cores, and step 2 the SQL Server
        version. A setting the function does not know goes into a last
        section, Other settings, under its own name.

    .PARAMETER Configuration
        Effective configurations from Merge-SqlWizardConfiguration, one per
        node, each with ComputerName, Settings, and Origin.

    .PARAMETER Node
        Nodes of the draft as hashtables with ComputerName, MemoryGB, and
        LogicalCores.

    .PARAMETER Topology
        Topology of the definition, for example Standalone.

    .PARAMETER SqlVersion
        SQL Server version of the definition, for example 2022.

    .EXAMPLE
        Get-SqlWizardReviewSection -Configuration $configurations -Node $state.Nodes -Topology 'Standalone' -SqlVersion '2022'

        Returns the sections Topology, Media, Features, Accounts, Storage,
        Network, and Configuration with their rows.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Configuration,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Node = @(),

        [Parameter()]
        [AllowEmptyString()]
        [string]
        $Topology,

        [Parameter()]
        [AllowEmptyString()]
        [string]
        $SqlVersion
    )

    # A plain hashtable: an ordered dictionary would read an int key as a position.
    $stepOrder = 1, 2, 3, 4, 5, 6, 8, 99
    $stepTitles = @{
        1  = 'Topology'
        2  = 'Media'
        3  = 'Features and instance'
        4  = 'Service accounts'
        5  = 'Storage'
        6  = 'Network'
        8  = 'Configuration'
        99 = 'Other settings'
    }

    # Step and label of every answer, in the order the wizard page shows them.
    $settingLayout = [ordered]@{
        domain              = @(1, 'Domain')
        edition             = @(2, 'Edition')
        mediaPath           = @(2, 'Setup media')
        mediaMode           = @(2, 'Media transfer')
        updatePath          = @(2, 'Cumulative update')
        productKeySecret    = @(2, 'Product key secret')
        features            = @(3, 'Features')
        instanceName        = @(3, 'Instance')
        collation           = @(3, 'Collation')
        engineAccount       = @(4, 'Database Engine service')
        agentAccount        = @(4, 'SQL Server Agent service')
        authenticationMode  = @(4, 'Authentication')
        saSecretName        = @(4, 'sa password secret')
        sysadminGroups      = @(4, 'sysadmin groups')
        dataPath            = @(5, 'Data')
        logPath             = @(5, 'Log')
        tempDbPath          = @(5, 'TempDB')
        backupPath          = @(5, 'Backup')
        checkAllocationUnit = @(5, '64 KB allocation unit check')
        tcpPort             = @(6, 'TCP port')
        openFirewall        = @(6, 'Windows firewall rule')
        tlsThumbprint       = @(6, 'TLS certificate thumbprint')
        registerSpn         = @(6, 'Register SPNs')
        maxMemoryMB         = @(8, 'Max server memory')
        maxDop              = @(8, 'MAXDOP')
        costThreshold       = @(8, 'Cost threshold for parallelism')
        tempDbFileCount     = @(8, 'TempDB data files')
        tempDbFileSizeMB    = @(8, 'TempDB file size')
        errorLogCount       = @(8, 'Error log files')
        optionalTools       = @(8, 'Optional tools')
        installSsms         = @(8, 'Install SSMS')
        ssmsPath            = @(8, 'SSMS layout')
    }

    $computerNames = @($Configuration | ForEach-Object -Process { [string]$_.ComputerName })
    $rows = @{}
    foreach ($step in $stepOrder) {
        $rows[$step] = [System.Collections.Generic.List[object]]::new()
    }

    $newRow = {
        param ([string]$Label, [string[]]$Values, [string[]]$Origins)
        $same = @($Values | Sort-Object -Unique).Count -le 1 -and @($Origins | Sort-Object -Unique).Count -le 1
        [pscustomobject]@{
            Label   = $Label
            Values  = $Values
            Origins = $Origins
            Same    = $same
        }
    }

    if ($Topology) {
        $rows[1].Add((& $newRow 'Topology' @($computerNames | ForEach-Object -Process { $Topology }) @($computerNames | ForEach-Object -Process { 'Definition' })))
    }
    if ($computerNames.Count -gt 0) {
        $facts = @(foreach ($computerName in $computerNames) {
                $nodeFacts = $Node | Where-Object -FilterScript { $null -ne $_ -and [string]$_['ComputerName'] -eq $computerName } | Select-Object -First 1
                if ($nodeFacts -and ($null -ne $nodeFacts['MemoryGB'] -or $null -ne $nodeFacts['LogicalCores'])) {
                    "$($nodeFacts['MemoryGB']) GB memory, $($nodeFacts['LogicalCores']) logical cores"
                }
                else {
                    'not entered'
                }
            })
        $rows[1].Add((& $newRow 'Node facts' $facts @($computerNames | ForEach-Object -Process { 'Node' })))
    }
    if ($SqlVersion) {
        $rows[2].Add((& $newRow 'SQL Server version' @($computerNames | ForEach-Object -Process { "SQL Server $SqlVersion" }) @($computerNames | ForEach-Object -Process { 'Definition' })))
    }

    $allKeys = @($Configuration | ForEach-Object -Process { $_.Settings.Keys } | Sort-Object -Unique)
    $orderedKeys = @(@($settingLayout.Keys | Where-Object -FilterScript { $_ -cin $allKeys }) + @($allKeys | Where-Object -FilterScript { $_ -cnotin $settingLayout.Keys }))
    foreach ($key in $orderedKeys) {
        $layout = if ($settingLayout.Contains($key)) { $settingLayout[$key] } else { @(99, $key) }
        $values = @(foreach ($nodeConfiguration in $Configuration) {
                if (@($nodeConfiguration.Settings.Keys) -ccontains $key) {
                    Format-SqlWizardSettingValue -Name $key -Value $nodeConfiguration.Settings[$key]
                }
                else {
                    'not set'
                }
            })
        $origins = @(foreach ($nodeConfiguration in $Configuration) {
                [string]$nodeConfiguration.Origin[$key]
            })
        $rows[$layout[0]].Add((& $newRow $layout[1] $values $origins))
    }

    foreach ($step in $stepOrder) {
        if ($rows[$step].Count -gt 0) {
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.ReviewSection'
                Step       = [int]$step
                Title      = $stepTitles[$step]
                Rows       = $rows[$step].ToArray()
            }
        }
    }
}
