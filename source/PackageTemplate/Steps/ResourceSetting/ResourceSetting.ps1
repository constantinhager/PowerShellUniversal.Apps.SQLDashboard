function Get-SqlStepResourceSettingTarget {
    <#
    .SYNOPSIS
        Returns the target values of max server memory, MAXDOP, and cost threshold.

    .DESCRIPTION
        Values whose origin is Computed or RunTime are recomputed from the
        node's real hardware with Test-DbaMaxMemory and Test-DbaMaxDop;
        explicit values stay as entered. Express is capped at 1410 MB.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepResourceSettingTarget -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $settings = $Context.Settings
    $isRunTime = {
        param ([string]$Name)
        $null -eq $settings[$Name] -or $Context.Origin[$Name] -in 'Computed', 'RunTime'
    }

    $target = [ordered]@{}
    $target['MaxServerMemory'] = if (& $isRunTime 'maxMemoryMB') {
        [long](Test-DbaMaxMemory -SqlInstance (Connect-SqlInstallInstance -Context $Context) -EnableException).RecommendedValue
    }
    else {
        [long]$settings['maxMemoryMB']
    }
    if ($settings['edition'] -ceq 'Express') {
        $target['MaxServerMemory'] = [math]::Min($target['MaxServerMemory'], 1410)
    }

    $target['MaxDegreeOfParallelism'] = if (& $isRunTime 'maxDop') {
        [long](Test-DbaMaxDop -SqlInstance (Connect-SqlInstallInstance -Context $Context) -EnableException | Select-Object -First 1).RecommendedMaxDop
    }
    else {
        [long]$settings['maxDop']
    }

    if ($null -ne $settings['costThreshold']) {
        $target['CostThresholdForParallelism'] = [long]$settings['costThreshold']
    }
    $target
}

function Get-SqlStepResourceSettingDifference {
    <#
    .SYNOPSIS
        Returns the names of the settings whose configured value differs from the target.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Target
        Target values from Get-SqlStepResourceSettingTarget.

    .EXAMPLE
        Get-SqlStepResourceSettingDifference -Context $Context -Target $target
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Target
    )

    $current = @{}
    foreach ($configuration in Get-DbaSpConfigure -SqlInstance (Connect-SqlInstallInstance -Context $Context) -Name ([string[]]@($Target.Keys)) -EnableException) {
        $current[$configuration.Name] = [long]$configuration.ConfiguredValue
    }
    foreach ($name in $Target.Keys) {
        if ($current[$name] -ne $Target[$name]) {
            $name
        }
    }
}

function Test-SqlStepResourceSetting {
    <#
    .SYNOPSIS
        Tests max server memory, MAXDOP, and the cost threshold.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepResourceSetting -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $target = Get-SqlStepResourceSettingTarget -Context $Context
    @(Get-SqlStepResourceSettingDifference -Context $Context -Target $target).Count -eq 0
}

function Set-SqlStepResourceSetting {
    <#
    .SYNOPSIS
        Sets the values that differ from their target.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepResourceSetting -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $target = Get-SqlStepResourceSettingTarget -Context $Context
    $changed = foreach ($name in Get-SqlStepResourceSettingDifference -Context $Context -Target $target) {
        if (-not $PSCmdlet.ShouldProcess($Context.SqlConnection, "Set $name to $($target[$name])")) {
            continue
        }
        switch ($name) {
            'MaxServerMemory' {
                $null = Set-DbaMaxMemory -SqlInstance (Connect-SqlInstallInstance -Context $Context) -Max $target[$name] -EnableException -Confirm:$false
            }
            'MaxDegreeOfParallelism' {
                $null = Set-DbaMaxDop -SqlInstance (Connect-SqlInstallInstance -Context $Context) -MaxDop ([int]$target[$name]) -EnableException -Confirm:$false
            }
            default {
                $null = Set-DbaSpConfigure -SqlInstance (Connect-SqlInstallInstance -Context $Context) -Name $name -Value $target[$name] -EnableException -Confirm:$false
            }
        }
        "$name = $($target[$name])"
    }
    @{ Message = "Set $(@($changed) -join ', ')." }
}
