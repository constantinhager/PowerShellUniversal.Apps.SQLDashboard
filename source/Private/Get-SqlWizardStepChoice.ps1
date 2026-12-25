function Get-SqlWizardStepChoice {
    <#
    .SYNOPSIS
        Lists the steps wizard step 9 shows for a definition, in run order.

    .DESCRIPTION
        Returns the built-in steps of the package template for orientation and
        the custom steps a definition may run (phase 2 plan P38 to P40): for
        every step name the newest version the customer has Enabled, and every
        version the definition already chose, also when the customer has since
        deprecated, retired, or turned it off. Each custom step tells whether it
        fits the topology, whether it may still be saved (Choosable), the mode
        and parameter values chosen, and the newest Enabled version when the
        chosen one is older. When a chosen profile sets the mode of a step's
        owner team (ExecutionMode), that mode wins over the one chosen in step
        9 and the step carries ModeLocked and ModeOrigin (phase 2 plan P44);
        a built-in step gets the team's mode, or Execute. Key names the fields of a custom step on the
        wizard page (its name, letters and digits only). The list is sorted by phase, the step's Order, and
        its name, the order the package runs the steps in.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER CustomerId
        The customer whose enabled steps are offered.

    .PARAMETER Topology
        The topology of the definition; a step for other topologies is shown
        with the reason and cannot be chosen.

    .PARAMETER Selected
        The custom steps the definition chose: entries with stepVersionId,
        mode, and parameters, as the draft stores them.

    .PARAMETER ExecutionMode
        The execution modes per owner team of the chosen profiles, as
        Get-SqlWizardExecutionMode returns them; none leaves step 9 free.

    .EXAMPLE
        Get-SqlWizardStepChoice -Context $context -CustomerId $customerId -Topology Standalone -Selected $state.CustomSteps

        Lists the built-in and custom steps for a standalone definition.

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
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]
        $Topology,

        [Parameter()]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]
        $Selected = @(),

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $ExecutionMode
    )

    $rule = Get-SqlWizardStepManifestRule
    $phaseIndex = @{}
    for ($index = 0; $index -lt $rule.Phases.Count; $index++) {
        $phaseIndex[$rule.Phases[$index]] = $index
    }
    $teamModes = @{}
    if ($ExecutionMode) {
        foreach ($team in $ExecutionMode.Keys) {
            $teamModes[[string]$team] = $ExecutionMode[$team]
        }
    }
    $chosen = @{}
    foreach ($entry in @($Selected | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] -and $_['stepVersionId'] })) {
        $chosen[[string]$entry['stepVersionId']] = $entry
    }

    $choices = [System.Collections.Generic.List[object]]::new()

    # The built-in steps run in every package; step 9 shows them grey so the custom steps have their place.
    $builtInPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'PackageTemplate\Steps'
    foreach ($manifestFile in @(Get-ChildItem -LiteralPath $builtInPath -Filter 'step.psd1' -Recurse -File -ErrorAction SilentlyContinue)) {
        $manifest = Import-PowerShellDataFile -LiteralPath $manifestFile.FullName
        $builtInTeam = if ($manifest['OwnerTeam']) { [string]$manifest['OwnerTeam'] } else { 'SQL' }
        $builtInMode = $teamModes[$builtInTeam]
        $choices.Add([pscustomobject]@{
                PSTypeName     = 'SqlWizard.StepChoice'
                BuiltIn        = $true
                Id             = $null
                Name           = [string]$manifest['Name']
                Description    = [string]$manifest['Description']
                OwnerTeam      = $builtInTeam
                Phase          = [string]$manifest['Phase']
                PhaseIndex     = [int]$phaseIndex[[string]$manifest['Phase']]
                Order          = [int]$manifest['Order']
                ExecutionModes = [string[]]@($manifest['ExecutionModes'])
                Applicable     = $true
                Selected       = $false
                Mode           = if ($builtInMode) { $builtInMode.Mode } else { 'Execute' }
                ModeLocked     = $null -ne $builtInMode
                ModeOrigin     = if ($builtInMode) { $builtInMode.Origin } else { $null }
            })
    }

    $steps = foreach ($module in @(Get-SqlWizardStepLibrary -Context $Context -CustomerId $CustomerId)) {
        foreach ($step in @($module.Steps)) {
            $step | Add-Member -NotePropertyName ModuleName -NotePropertyValue $module.ModuleName -PassThru |
                Add-Member -NotePropertyName ModuleStatus -NotePropertyValue $module.Status -PassThru
        }
    }
    foreach ($group in @($steps | Group-Object -Property Name)) {
        $versions = @($group.Group | Sort-Object -Property @{ Expression = { [version]$_.Version }; Descending = $true })
        $newest = $versions | Where-Object -FilterScript { $_.State -eq 'Enabled' -and $_.ModuleStatus -ne 'Retired' } | Select-Object -First 1
        $picked = @($versions | Where-Object -FilterScript { $chosen.ContainsKey([string]$_.Id) })
        $shown = if ($picked.Count -gt 0) { $picked } elseif ($newest) { @($newest) } else { @() }
        foreach ($step in $shown) {
            $entry = $chosen[[string]$step.Id]
            $fits = [string]::IsNullOrEmpty($Topology) -or $step.Topologies -contains $Topology
            $choosable = $step.State -in 'Enabled', 'Deprecated' -and $step.ModuleStatus -ne 'Retired'
            $reason = if (-not $fits) {
                "Only for the topologies $($step.Topologies -join ', '); this definition is $Topology."
            }
            elseif (-not $choosable) {
                if ($step.ModuleStatus -eq 'Retired' -or $step.State -eq 'Retired') { "Version $($step.Version) is retired." } else { "Version $($step.Version) is turned off for this customer." }
            }
            $parameterValues = if ($entry -and $entry['parameters'] -is [System.Collections.IDictionary]) { $entry['parameters'] } else { @{} }
            $teamMode = if ($step.OwnerTeam) { $teamModes[[string]$step.OwnerTeam] } else { $null }
            $choices.Add([pscustomobject]@{
                    PSTypeName     = 'SqlWizard.StepChoice'
                    BuiltIn        = $false
                    Id             = $step.Id
                    Key            = $step.Name
                    Name           = $step.Name
                    Version        = $step.Version
                    ModuleName     = $step.ModuleName
                    Description    = $step.Description
                    Owner          = $step.Owner
                    OwnerTeam      = $step.OwnerTeam
                    Phase          = $step.Phase
                    PhaseIndex     = [int]$phaseIndex[[string]$step.Phase]
                    Order          = $step.Order
                    Scope          = $step.Scope
                    Topologies     = $step.Topologies
                    ExecutionModes = $step.ExecutionModes
                    RequiresReboot = $step.RequiresReboot
                    DependsOn      = $step.DependsOn
                    Parameters     = $step.Parameters
                    Manifest       = $step.Manifest
                    Hash           = $step.Hash
                    State          = $step.State
                    ModuleStatus   = $step.ModuleStatus
                    Applicable     = $fits
                    Choosable      = $choosable
                    Reason         = $reason
                    Selected       = $null -ne $entry
                    Mode           = if ($teamMode) { $teamMode.Mode } elseif ($entry -and $entry['mode']) { [string]$entry['mode'] } else { $null }
                    ModeLocked     = $null -ne $teamMode
                    ModeOrigin     = if ($teamMode) { $teamMode.Origin } else { $null }
                    Values         = $parameterValues
                    NewerId        = if ($newest -and $newest.Id -ne $step.Id -and [version]$newest.Version -gt [version]$step.Version) { $newest.Id } else { $null }
                    NewerVersion   = if ($newest -and $newest.Id -ne $step.Id -and [version]$newest.Version -gt [version]$step.Version) { $newest.Version } else { $null }
                    NewerStep      = if ($newest -and $newest.Id -ne $step.Id -and [version]$newest.Version -gt [version]$step.Version) { $newest } else { $null }
                })
        }
    }

    # A chosen version the library no longer holds stays visible, so the author can remove it.
    $knownIds = @($choices | Where-Object -FilterScript { $_.Id } | ForEach-Object -Process { [string]$_.Id })
    foreach ($missingId in @($chosen.Keys | Where-Object -FilterScript { $_ -notin $knownIds })) {
        $choices.Add([pscustomobject]@{
                PSTypeName     = 'SqlWizard.StepChoice'
                BuiltIn        = $false
                Id             = $missingId
                Key            = 'Missing' + ($missingId -replace '[^A-Za-z0-9]', '')
                Name           = 'Unknown step'
                Version        = ''
                ModuleName     = ''
                Description    = 'The library no longer holds this step version.'
                OwnerTeam      = ''
                Phase          = ''
                PhaseIndex     = $rule.Phases.Count
                Order          = 0
                Topologies     = [string[]]@()
                ExecutionModes = [string[]]@()
                DependsOn      = [string[]]@()
                Parameters     = @()
                Hash           = $null
                State          = 'Missing'
                Applicable     = $false
                Choosable      = $false
                Reason         = 'The library no longer holds this step version; remove it.'
                Selected       = $true
                Mode           = [string]$chosen[$missingId]['mode']
                ModeLocked     = $false
                ModeOrigin     = $null
                Values         = @{}
                NewerId        = $null
                NewerVersion   = $null
                NewerStep      = $null
            })
    }

    $choices | Sort-Object -Property PhaseIndex, Order, Name
}
