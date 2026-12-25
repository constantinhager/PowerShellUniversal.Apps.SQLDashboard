function Merge-SqlWizardConfiguration {
    <#
    .SYNOPSIS
        Merges the configuration layers into the effective configuration of one node.

    .DESCRIPTION
        Merges the baseline, the definition, the node, and the chosen profiles
        in the order of their layers: a later layer replaces a setting of an
        earlier one as a whole (phase 2 plan P33). The baseline holds the
        defaults; what a chosen profile sets always wins, over the definition
        and the node as well (decision 2026-12-20).
        Max memory, MAXDOP, and the TempDB file count that no layer sets are
        computed from the node's facts (spec rule W1); without the fact they
        stay empty for the orchestrator to compute at run time. The media
        mode is the profile setting mediaMode and defaults to Copy. For every
        setting the result records its origin: Baseline, the origin label of
        a profile such as Environment Prod, Definition, Node, Computed,
        RunTime, or Default. A layer that sets an unknown setting is refused.

    .PARAMETER Baseline
        Settings of the global baseline profile.

    .PARAMETER ProfileLayer
        The profiles the definition chose, in layer order, each with Origin,
        the label recorded for its values, and Settings.

    .PARAMETER Definition
        Answers of the definition version.

    .PARAMETER Node
        Node of the definition version, with ComputerName, MemoryGB,
        LogicalCores, and Overrides, the node layer.


    .EXAMPLE
        Merge-SqlWizardConfiguration -Baseline @{ costThreshold = 50 } -Definition $version.Answers -Node $version.Nodes[0]

        Returns the node's effective settings and the layer each one comes from.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $Baseline,

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [System.Object[]]
        $ProfileLayer = @(),

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Definition,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Node
    )

    $knownSettings = @(Get-SqlWizardAnswerName) + 'mediaMode'
    $retiredSettings = @(Get-SqlWizardAnswerName -Retired)

    # Ordinal key order keeps the rendered package deterministic (plan: package content rules).
    $settings = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
    $origin = [System.Collections.Generic.SortedDictionary[string, string]]::new([System.StringComparer]::Ordinal)

    $layers = [ordered]@{ Baseline = $Baseline }
    $layers['Definition'] = $Definition
    $layers['Node'] = $Node.Overrides
    foreach ($profileItem in @($ProfileLayer | Where-Object -FilterScript { $null -ne $_ })) {
        $layers[[string]$profileItem.Origin] = $profileItem.Settings
    }

    foreach ($layerName in $layers.Keys) {
        $layer = $layers[$layerName]
        if ($null -eq $layer) {
            continue
        }
        if ($layer -isnot [System.Collections.IDictionary]) {
            throw [System.ArgumentException]::new("The $layerName layer must be a set of named settings.")
        }

        foreach ($key in $layer.Keys) {
            if ($key -cin $retiredSettings) {
                continue
            }
            if ($key -cnotin $knownSettings) {
                throw [System.ArgumentException]::new("The $layerName layer sets the unknown setting '$key'.")
            }
            if ($null -eq $layer[$key]) {
                continue
            }
            $settings[$key] = $layer[$key]
            $origin[$key] = $layerName
        }
    }

    if (-not $settings.ContainsKey('mediaMode')) {
        $settings['mediaMode'] = 'Copy'
        $origin['mediaMode'] = 'Default'
    }

    $edition = if ($settings.ContainsKey('edition')) { [string]$settings['edition'] } else { $null }
    $computed = Get-SqlWizardComputedDefault -MemoryGB $Node.MemoryGB -LogicalCores $Node.LogicalCores -Edition $edition
    foreach ($key in $computed.Keys) {
        if ($settings.ContainsKey($key)) {
            continue
        }
        $settings[$key] = $computed[$key]
        $origin[$key] = if ($null -ne $computed[$key]) { 'Computed' } else { 'RunTime' }
    }

    [pscustomobject]@{
        PSTypeName   = 'SqlWizard.EffectiveConfiguration'
        ComputerName = [string]$Node.ComputerName
        Settings     = $settings
        Origin       = $origin
    }
}
