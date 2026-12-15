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
        whole. Returns nothing when both states are equal.

    .PARAMETER Previous
        Earlier state with Topology, SqlVersion, Answers, and Nodes, usually
        the latest saved version.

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
}
