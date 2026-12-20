function Compare-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Lists the changes between two states of an install definition.

    .DESCRIPTION
        Compares topology, SQL Server version, every answer, and the nodes
        (by computer name: memory, cores, and volumes) and returns one line
        per change, as step 10 shows it: "+ name value" for an addition,
        "- name value" for a removal, and "~ name old -> new" for a change.
        Values are shown as compact JSON, so lists and accounts compare as a
        whole. When both states carry Layers (phase 2 plan P33), it also lists
        a changed baseline setting ("~ baseline tcpPort 1433 -> 14330"), a
        changed profile choice per layer ("~ profile Environment Prod -> Dev"),
        and a changed setting of a profile chosen in both ("~ Environment Prod
        maxDop 4 -> 8"). Returns nothing when both states are equal.

    .PARAMETER Previous
        Earlier state with Topology, SqlVersion, Answers, Nodes, and optionally
        Layers, usually the latest saved version.

    .PARAMETER Current
        Later state with the same properties, usually the user's draft.

    .EXAMPLE
        Compare-SqlWizardDefinition -Previous $version -Current $draftState

        Returns, for example, "~ maxMemoryMB 57344 -> 58368".

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Previous,

        [Parameter(Mandatory)]
        [System.Object]
        $Current
    )

    $show = {
        param ($Value)
        if ($null -eq $Value) {
            return ''
        }
        if ($Value -is [string]) {
            return $Value
        }
        ConvertTo-Json -InputObject $Value -Depth 16 -Compress
    }

    $compare = {
        param ([string]$Name, $Old, $New)
        $oldText = & $show $Old
        $newText = & $show $New
        if ($oldText -ceq $newText) {
            return
        }
        if ($oldText.Length -eq 0) {
            "+ $Name $newText"
        }
        elseif ($newText.Length -eq 0) {
            "- $Name $oldText"
        }
        else {
            "~ $Name $oldText -> $newText"
        }
    }

    & $compare 'topology' $Previous.Topology $Current.Topology
    & $compare 'sqlVersion' $Previous.SqlVersion $Current.SqlVersion

    $oldAnswers = if ($Previous.Answers -is [System.Collections.IDictionary]) { $Previous.Answers } else { @{} }
    $newAnswers = if ($Current.Answers -is [System.Collections.IDictionary]) { $Current.Answers } else { @{} }
    foreach ($name in @(@($oldAnswers.Keys) + @($newAnswers.Keys) | Sort-Object -Unique)) {
        & $compare $name $oldAnswers[$name] $newAnswers[$name]
    }

    $nodeText = {
        param ($Node)
        [ordered]@{
            MemoryGB     = $Node['MemoryGB']
            LogicalCores = $Node['LogicalCores']
            Volumes      = @($Node['Volumes'] | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { [ordered]@{ Letter = $_['Letter']; SizeGB = $_['SizeGB'] } })
        }
    }
    $oldNodes = @($Previous.Nodes | Where-Object -FilterScript { $null -ne $_ })
    $newNodes = @($Current.Nodes | Where-Object -FilterScript { $null -ne $_ })
    foreach ($name in @(@($oldNodes | ForEach-Object -Process { $_['ComputerName'] }) + @($newNodes | ForEach-Object -Process { $_['ComputerName'] }) | Where-Object -FilterScript { $_ } | Sort-Object -Unique)) {
        $oldNode = $oldNodes | Where-Object -FilterScript { $_['ComputerName'] -eq $name } | Select-Object -First 1
        $newNode = $newNodes | Where-Object -FilterScript { $_['ComputerName'] -eq $name } | Select-Object -First 1
        if (-not $oldNode) {
            "+ node $name"
        }
        elseif (-not $newNode) {
            "- node $name"
        }
        else {
            & $compare "node $name" (& $nodeText $oldNode) (& $nodeText $newNode)
        }
    }

    if ($null -ne $Previous.Layers -and $null -ne $Current.Layers) {
        $compareSettings = {
            param ([string]$Prefix, $Old, $New)
            $oldSettings = if ($Old -is [System.Collections.IDictionary]) { $Old } else { @{} }
            $newSettings = if ($New -is [System.Collections.IDictionary]) { $New } else { @{} }
            foreach ($key in @(@($oldSettings.Keys) + @($newSettings.Keys) | Sort-Object -Unique)) {
                & $compare "$Prefix $key" $oldSettings[$key] $newSettings[$key]
            }
        }
        & $compareSettings 'baseline' $Previous.Layers.Baseline $Current.Layers.Baseline

        $oldProfiles = @($Previous.Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })
        $newProfiles = @($Current.Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })
        $layerNames = [System.Collections.Generic.List[string]]::new()
        foreach ($layerName in @($oldProfiles.LayerName) + @($newProfiles.LayerName)) {
            if ($layerName -and -not $layerNames.Contains($layerName)) {
                $layerNames.Add($layerName)
            }
        }
        foreach ($layerName in $layerNames) {
            $oldProfile = $oldProfiles | Where-Object -FilterScript { $_.LayerName -eq $layerName } | Select-Object -First 1
            $newProfile = $newProfiles | Where-Object -FilterScript { $_.LayerName -eq $layerName } | Select-Object -First 1
            if ($oldProfile -and $newProfile -and $oldProfile.ProfileId -eq $newProfile.ProfileId) {
                & $compareSettings "$layerName $($newProfile.ProfileName)" $oldProfile.Settings $newProfile.Settings
            }
            else {
                & $compare "profile $layerName" $oldProfile.ProfileName $newProfile.ProfileName
            }
        }
    }
}
