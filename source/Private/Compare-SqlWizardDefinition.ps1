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

        With -Detail it returns one SqlWizard.Change record per change instead,
        for the side by side table of step 10: Kind (Added, Changed, or
        Removed), Name, Label, Before, After (readable text, empty when not
        set), From (where the new value comes from: Definition, Baseline, or
        a profile such as Environment Prod), Note, NoEffect, and Winner. Answers
        are compared after the chosen profiles are applied, so a value a
        profile sets shows with that profile. A change that does not reach the
        server has NoEffect set and Winner naming the profile whose value
        applies: OwnValue for an own value a profile overrides in both states
        (for example removed by Use the profile values), LaterProfile for a
        profile setting a later layer overrides. NoEffect is empty otherwise.
        Every text line has at least one record, so both are empty together.

    .PARAMETER Previous
        Earlier state with Topology, SqlVersion, Answers, Nodes, and optionally
        Layers, usually the latest saved version.

    .PARAMETER Current
        Later state with the same properties, usually the user's draft.

    .PARAMETER Detail
        Returns one record per change for a table instead of text lines.

    .EXAMPLE
        Compare-SqlWizardDefinition -Previous $version -Current $draftState

        Returns, for example, "~ maxMemoryMB 57344 -> 58368".

    .EXAMPLE
        Compare-SqlWizardDefinition -Previous $version -Current $draftState -Detail

        Returns, for example, a record with Kind Changed, Label TCP port,
        Before 1433, After 5000, and From Environment Prod.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string], [System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Previous,

        [Parameter(Mandatory)]
        [System.Object]
        $Current,

        [Parameter()]
        [switch]
        $Detail
    )

    if ($Detail) {
        $labels = @{
            topology   = 'Topology'
            sqlVersion = 'SQL Server version'
        }
        foreach ($entry in Get-SqlWizardProfileSettingCatalog) {
            $labels[$entry.Name] = $entry.Label
        }
        # Keys sorted: the draft and a saved version may store an account's name and type in another order (2026-12-25).
        $key = {
            param ($Value)
            if ($null -eq $Value) { return '' }
            if ($Value -is [string]) { return $Value }
            ConvertTo-SqlWizardCanonicalJson -Value $Value
        }
        $text = {
            param ([string]$Name, $Value)
            if ($null -eq $Value -or ($Value -is [string] -and $Value.Length -eq 0)) {
                return ''
            }
            Format-SqlWizardSettingValue -Name $Name -Value $Value
        }
        $record = {
            param ([string]$Name, [string]$Label, [string]$Before, [string]$After, [string]$From, [string]$Note, [string]$NoEffect, [string]$Winner)
            [pscustomobject]@{
                PSTypeName = 'SqlWizard.Change'
                Kind       = if ($Before.Length -eq 0) { 'Added' } elseif ($After.Length -eq 0) { 'Removed' } else { 'Changed' }
                Name       = $Name
                Label      = $Label
                Before     = $Before
                After      = $After
                From       = if ($After.Length -gt 0) { $From } else { '' }
                Note       = $Note
                NoEffect   = $NoEffect
                Winner     = $Winner
            }
        }
        $labelOf = {
            param ([string]$Name)
            if ($labels.ContainsKey($Name)) { $labels[$Name] } else { $Name }
        }

        foreach ($name in 'topology', 'sqlVersion') {
            $property = if ($name -eq 'topology') { 'Topology' } else { 'SqlVersion' }
            if ((& $key $Previous.$property) -cne (& $key $Current.$property)) {
                & $record $name $labels[$name] ([string]$Previous.$property) ([string]$Current.$property) 'Definition' ''
            }
        }

        $hasLayers = $null -ne $Previous.Layers -and $null -ne $Current.Layers
        $answerNames = @(Get-SqlWizardAnswerName)
        $originOf = {
            param ($ChosenProfile)
            if ($ChosenProfile.Origin) { [string]$ChosenProfile.Origin } else { "$($ChosenProfile.LayerName) $($ChosenProfile.ProfileName)" }
        }
        # Answers after the chosen profiles, a later layer over an earlier one, with the profile each applied value comes from.
        $applied = {
            param ($State)
            $own = if ($State.Answers -is [System.Collections.IDictionary]) { $State.Answers } else { @{} }
            $values = @{}
            $origins = @{}
            foreach ($name in @($own.Keys)) {
                $values[$name] = $own[$name]
            }
            if ($hasLayers) {
                foreach ($chosenProfile in @($State.Layers.Profiles | Where-Object -FilterScript { $null -ne $_ })) {
                    $settings = if ($chosenProfile.Settings -is [System.Collections.IDictionary]) { $chosenProfile.Settings } else { @{} }
                    foreach ($name in @($settings.Keys)) {
                        if ($name -cin $answerNames) {
                            $values[$name] = $settings[$name]
                            $origins[$name] = & $originOf $chosenProfile
                        }
                    }
                }
            }
            @{ Own = $own; Values = $values; Origins = $origins }
        }
        $old = & $applied $Previous
        $new = & $applied $Current
        $names = @(@($old.Own.Keys) + @($new.Own.Keys) + @($old.Values.Keys) + @($new.Values.Keys) | Sort-Object -Unique)
        $appliedChanged = @{}
        foreach ($name in $names) {
            $from = if ($new.Origins.ContainsKey($name)) { $new.Origins[$name] } else { 'Definition' }
            if ((& $key $old.Values[$name]) -cne (& $key $new.Values[$name])) {
                $appliedChanged[$name] = $true
                & $record $name (& $labelOf $name) (& $text $name $old.Values[$name]) (& $text $name $new.Values[$name]) $from ''
            }
            elseif ((& $key $old.Own[$name]) -cne (& $key $new.Own[$name])) {
                # A profile overrides the own value in both states, so the value that applies did not change.
                $winner = if ($new.Origins.ContainsKey($name)) { $new.Origins[$name] } else { $old.Origins[$name] }
                $change = & $record $name (& $labelOf $name) (& $text $name $old.Own[$name]) (& $text $name $new.Own[$name]) 'Definition' "$winner sets the value that applies." 'OwnValue' $winner
                $change.From = $winner
                $change
            }
        }

        $nodeText = {
            param ($Node)
            $parts = @(
                if ($null -ne $Node['MemoryGB']) { "$($Node['MemoryGB']) GB" }
                if ($null -ne $Node['LogicalCores']) { "$($Node['LogicalCores']) cores" }
                foreach ($volume in @($Node['Volumes'] | Where-Object -FilterScript { $null -ne $_ })) {
                    "$($volume['Letter']): $($volume['SizeGB']) GB"
                }
            )
            if ($parts.Count) { $parts -join ', ' } else { 'added' }
        }
        $oldNodes = @($Previous.Nodes | Where-Object -FilterScript { $null -ne $_ })
        $newNodes = @($Current.Nodes | Where-Object -FilterScript { $null -ne $_ })
        foreach ($name in @(@($oldNodes | ForEach-Object -Process { $_['ComputerName'] }) + @($newNodes | ForEach-Object -Process { $_['ComputerName'] }) | Where-Object -FilterScript { $_ } | Sort-Object -Unique)) {
            $oldNode = $oldNodes | Where-Object -FilterScript { $_['ComputerName'] -eq $name } | Select-Object -First 1
            $newNode = $newNodes | Where-Object -FilterScript { $_['ComputerName'] -eq $name } | Select-Object -First 1
            $before = if ($oldNode) { & $nodeText $oldNode } else { '' }
            $after = if ($newNode) { & $nodeText $newNode } else { '' }
            if ($before -cne $after) {
                & $record "node $name" "Node $name" $before $after '' ''
            }
        }

        if ($hasLayers) {
            $oldBaseline = if ($Previous.Layers.Baseline -is [System.Collections.IDictionary]) { $Previous.Layers.Baseline } else { @{} }
            $newBaseline = if ($Current.Layers.Baseline -is [System.Collections.IDictionary]) { $Current.Layers.Baseline } else { @{} }
            foreach ($name in @(@($oldBaseline.Keys) + @($newBaseline.Keys) | Sort-Object -Unique)) {
                if ((& $key $oldBaseline[$name]) -cne (& $key $newBaseline[$name])) {
                    & $record "baseline $name" "$(& $labelOf $name) (baseline)" (& $text $name $oldBaseline[$name]) (& $text $name $newBaseline[$name]) 'Baseline' ''
                }
            }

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
                    $origin = & $originOf $newProfile
                    $oldSettings = if ($oldProfile.Settings -is [System.Collections.IDictionary]) { $oldProfile.Settings } else { @{} }
                    $newSettings = if ($newProfile.Settings -is [System.Collections.IDictionary]) { $newProfile.Settings } else { @{} }
                    foreach ($name in @(@($oldSettings.Keys) + @($newSettings.Keys) | Sort-Object -Unique)) {
                        # A changed answer that applies is listed above with this profile as its source.
                        if ((& $key $oldSettings[$name]) -ceq (& $key $newSettings[$name]) -or $appliedChanged.ContainsKey($name)) {
                            continue
                        }
                        $winner = if ($new.Origins.ContainsKey($name)) { $new.Origins[$name] } else { '' }
                        if ($winner -and $winner -cne $origin) {
                            & $record "$origin $name" (& $labelOf $name) (& $text $name $oldSettings[$name]) (& $text $name $newSettings[$name]) $origin "$winner sets the value that applies." 'LaterProfile' $winner
                        }
                        else {
                            & $record "$origin $name" "$(& $labelOf $name) ($origin)" (& $text $name $oldSettings[$name]) (& $text $name $newSettings[$name]) $origin '' '' ''
                        }
                    }
                }
                else {
                    $before = if ($oldProfile) { [string]$oldProfile.ProfileName } else { '' }
                    $after = if ($newProfile) { [string]$newProfile.ProfileName } else { '' }
                    & $record "profile $layerName" "Profile $layerName" $before $after '' ''
                }
            }
        }
        return
    }

    $show = {
        param ($Value)
        if ($null -eq $Value) {
            return ''
        }
        if ($Value -is [string]) {
            return $Value
        }
        ConvertTo-SqlWizardCanonicalJson -Value $Value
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
