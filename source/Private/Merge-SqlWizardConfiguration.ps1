function Merge-SqlWizardConfiguration {
    <#
    .SYNOPSIS
        Merges the configuration layers into the effective configuration of one node.

    .DESCRIPTION
        Merges the baseline, environment, site, definition, and node layers
        from general to specific: a later layer replaces a setting of an
        earlier one as a whole. Max memory, MAXDOP, and the TempDB file count
        that no layer sets are computed from the node's facts (spec rule W1);
        without the fact they stay empty for the orchestrator to compute at run
        time. The media mode comes from the environment profile and defaults
        to Copy. For every setting the result records its origin: Baseline,
        Environment, Site, Definition, Node, Computed, RunTime, or Default.
        A layer that sets an unknown setting is refused. Policies follow in
        phase 2.

    .PARAMETER Baseline
        Settings of the global baseline profile.

    .PARAMETER Environment
        Settings of the environment profile, for example Dev or Prod.

    .PARAMETER Site
        Settings of the site profile.

    .PARAMETER Definition
        Answers of the definition version.

    .PARAMETER Node
        Node of the definition version, with ComputerName, MemoryGB,
        LogicalCores, and Overrides, the node layer.

    .PARAMETER MediaMode
        Media mode of the environment profile: Copy or CredSsp.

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
        [AllowNull()]
        [System.Collections.IDictionary]
        $Environment,

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $Site,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Definition,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [System.Object]
        $Node,

        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [ValidateSet('', 'Copy', 'CredSsp')]
        [string]
        $MediaMode
    )

    $knownSettings = @(Get-SqlWizardAnswerName)
    $retiredSettings = @(Get-SqlWizardAnswerName -Retired)

    # Ordinal key order keeps the rendered package deterministic (plan: package content rules).
    $settings = [System.Collections.Generic.SortedDictionary[string, object]]::new([System.StringComparer]::Ordinal)
    $origin = [System.Collections.Generic.SortedDictionary[string, string]]::new([System.StringComparer]::Ordinal)

    $layers = [ordered]@{
        Baseline    = $Baseline
        Environment = $Environment
        Site        = $Site
        Definition  = $Definition
        Node        = $Node.Overrides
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

    if ($MediaMode) {
        $settings['mediaMode'] = $MediaMode
        $origin['mediaMode'] = 'Environment'
    }
    else {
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
