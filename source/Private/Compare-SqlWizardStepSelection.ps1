function Compare-SqlWizardStepSelection {
    <#
    .SYNOPSIS
        Compares the custom steps of a draft with those of the saved version.

    .DESCRIPTION
        Returns one row per custom step for the custom step table of wizard
        step 10 (phase 2 plan P41), in run order: the steps the draft chose and
        the steps the saved version pinned but the draft dropped. Steps match
        by name, so a newer version of the same step is a change. Kind is
        Added, Changed, Removed, or Same. Each row lists the parameters with
        the draft's value, the saved value, whether it changed, and whether a
        required value is missing; values are shown as text (lists joined
        with commas, Yes or No for a switch).

    .PARAMETER Choice
        The step choices from Get-SqlWizardStepChoice for the draft, with the
        chosen steps marked Selected.

    .PARAMETER Previous
        The custom steps of the saved version (CustomSteps of
        Get-SqlWizardDefinitionVersion); empty when no version is saved.

    .EXAMPLE
        Compare-SqlWizardStepSelection -Choice $choices -Previous $version.CustomSteps

        Lists the custom steps of the draft against the saved version.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Choice,

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]
        $Previous = @()
    )

    $format = {
        param ($Value)
        if ($null -eq $Value) {
            return $null
        }
        if ($Value -is [bool]) {
            return $(if ($Value) { 'Yes' } else { 'No' })
        }
        if ($Value -is [array] -or ($Value -is [System.Collections.IList] -and $Value -isnot [string])) {
            $text = @($Value | ForEach-Object -Process { [string]$_ }) -join ', '
            return $(if ($text.Length -gt 0) { $text } else { $null })
        }
        $text = [string]$Value
        if ($text.Length -gt 0) { $text } else { $null }
    }
    $phases = (Get-SqlWizardStepManifestRule).Phases
    $before = @{}
    foreach ($item in @($Previous | Where-Object -FilterScript { $null -ne $_ })) {
        $before[[string]$item.Name] = $item
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($step in @($Choice | Where-Object -FilterScript { -not $_.BuiltIn -and $_.Selected })) {
        $old = $before[[string]$step.Name]
        $oldValues = if ($old -and $old.Parameters -is [System.Collections.IDictionary]) { $old.Parameters } else { @{} }
        $values = if ($step.Values -is [System.Collections.IDictionary]) { $step.Values } else { @{} }
        $parameters = @(foreach ($definition in @($step.Parameters | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })) {
                $name = [string]$definition['Name']
                $value = & $format $values[$name]
                $oldValue = & $format $oldValues[$name]
                [pscustomobject]@{
                    Name     = $name
                    Value    = $value
                    Before   = $oldValue
                    Changed  = $null -ne $old -and $value -cne $oldValue
                    Missing  = [bool]$definition['Required'] -and $null -eq $value
                }
            })
        $kind = if (-not $old) {
            'Added'
        }
        elseif ($old.StepVersionId -ne $step.Id -or $old.Mode -cne $step.Mode -or @($parameters | Where-Object -Property Changed).Count -gt 0) {
            'Changed'
        }
        else {
            'Same'
        }
        $rows.Add([pscustomobject]@{
                PSTypeName    = 'SqlWizard.StepReviewRow'
                Kind          = $kind
                Name          = $step.Name
                StepVersionId = $step.Id
                Phase         = $step.Phase
                PhaseIndex    = $step.PhaseIndex
                Order         = $step.Order
                Version       = $step.Version
                BeforeVersion = if ($old) { $old.Version } else { $null }
                Mode          = $step.Mode
                BeforeMode    = if ($old) { $old.Mode } else { $null }
                OwnerTeam     = $step.OwnerTeam
                Parameters    = $parameters
            })
        if ($old) {
            $before.Remove([string]$step.Name)
        }
    }
    foreach ($old in $before.Values) {
        $oldValues = if ($old.Parameters -is [System.Collections.IDictionary]) { $old.Parameters } else { @{} }
        $rows.Add([pscustomobject]@{
                PSTypeName    = 'SqlWizard.StepReviewRow'
                Kind          = 'Removed'
                Name          = $old.Name
                StepVersionId = $old.StepVersionId
                Phase         = $old.Phase
                PhaseIndex    = [array]::IndexOf($phases, [string]$old.Phase)
                Order         = $old.Order
                Version       = $null
                BeforeVersion = $old.Version
                Mode          = $null
                BeforeMode    = $old.Mode
                OwnerTeam     = $old.OwnerTeam
                Parameters    = @(foreach ($name in @($oldValues.Keys | Sort-Object)) {
                        [pscustomobject]@{ Name = [string]$name; Value = $null; Before = & $format $oldValues[$name]; Changed = $true; Missing = $false }
                    })
            })
    }
    $rows | Sort-Object -Property PhaseIndex, Order, Name
}
