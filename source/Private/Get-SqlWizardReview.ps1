function Get-SqlWizardReview {
    <#
    .SYNOPSIS
        Returns the step 10 review of the caller's draft.

    .DESCRIPTION
        Checks the user's draft of an install definition as a whole, the way
        saving a version does, and then checks the settings of every node after
        the baseline and the chosen profiles are merged in with their current
        settings, the way the next saved version keeps them. Returns the errors (Step, Field, Message),
        a list of policy checks with the result Passed, Warning, or Failed,
        the effective settings per node with the layer each value comes from,
        the same settings grouped by wizard step as readable text (Sections,
        from Get-SqlWizardReviewSection), and the changes since the latest
        saved version, including a changed profile choice and profile values
        that changed since that version was saved: as text lines (Changes) and
        as records for the side by side table (ChangeDetails, with
        LatestSavedAt, the time the latest version was saved). CustomSteps
        lists the custom steps of step 9 against the saved version
        (Compare-SqlWizardStepSelection, plan P41); their problems are errors
        of step 9. A changed custom step is also a row of Changes and
        ChangeDetails, labelled Custom step <name>; StepChanges counts them. CanSave is true when
        the user has the Author permission, nothing is invalid, and something
        changed. The caller needs the Read permission on the definition's
        customer. Violations lists every broken policy of the baseline and
        the chosen profiles (Get-SqlWizardPolicyViolation, plan P34); a
        violation, like an error, keeps CanSave false. Requests lists what
        the owner teams whose steps run in Handoff or Verify must provide
        (Get-SqlWizardOwnerTeamRequest, plan P46), and RequestsMarkdown the
        prerequisites/requests.md the next package carries, empty without a
        Handoff request. RequestStatus compares them with the requests the
        definition has stored (Compare-SqlWizardPrerequisiteRequest, WP15):
        the status of each and what the next package changes.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext; its permissions apply.

    .PARAMETER DefinitionId
        ID of the install definition to review.

    .EXAMPLE
        $review = Get-SqlWizardReview -Context $Context -DefinitionId $DefinitionId

        Returns the review that step 10 of the wizard shows.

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
        $DefinitionId
    )

    $state = Get-SqlWizardDraftState -Context $Context -DefinitionId $DefinitionId
    $supportedVersions = [string[]]@((Get-SqlWizardSqlVersion -Context $Context).Version)

    $draftErrors = @(Test-SqlWizardDefinition -Topology $state.Topology -SqlVersion $state.SqlVersion -Answers $state.AppliedAnswers -Node $state.Nodes -SupportedSqlVersion $supportedVersions)

    $layers = $state.Layers
    $configurations = @(foreach ($node in $state.Nodes) {
            $mergeParameters = @{
                Baseline     = $layers.Baseline
                ProfileLayer = $layers.Profiles
                Definition   = $state.Answers
                Node         = $node
            }
            Merge-SqlWizardConfiguration @mergeParameters
        })

    # Profiles can add or override settings, so the merged settings per node are checked again.
    $nodeErrors = @(if ($draftErrors.Count -eq 0) {
            foreach ($configuration in $configurations) {
                $answers = @{}
                foreach ($key in $configuration.Settings.Keys) {
                    if ($key -cne 'mediaMode') {
                        $answers[$key] = $configuration.Settings[$key]
                    }
                }
                $node = $state.Nodes | Where-Object -FilterScript { $_['ComputerName'] -eq $configuration.ComputerName } | Select-Object -First 1
                foreach ($validationError in Test-SqlWizardDefinition -Topology $state.Topology -SqlVersion $state.SqlVersion -Answers $answers -Node @($node) -SupportedSqlVersion $supportedVersions) {
                    [pscustomobject]@{
                        PSTypeName = 'SqlWizard.ValidationError'
                        Step       = $validationError.Step
                        Field      = "$($configuration.ComputerName): $($validationError.Field)"
                        Message    = $validationError.Message
                    }
                }
            }
        })

    # The custom steps of step 9 (plan P38 to P41): the customer's library as it is today decides what may be saved.
    $stepChoices = @(Get-SqlWizardStepChoice -Context $Context -CustomerId $state.Definition.CustomerId -Topology $state.Topology -Selected @($state.CustomSteps) -ExecutionMode (Get-SqlWizardExecutionMode -Layers $layers))
    $stepErrors = @(Test-SqlWizardStepSelection -Choice $stepChoices)
    # Policies of the baseline and the chosen profiles, always the current ones, on every node after the merge (plan P34).
    $violations = @(Get-SqlWizardPolicyViolation -Configuration $configurations -Node $state.Nodes -Layers $layers)

    $checks = [System.Collections.Generic.List[object]]::new()
    $addCheck = {
        param ([string]$Name, [string]$Result, [string]$Detail)
        $checks.Add([pscustomobject]@{ Check = $Name; Result = $Result; Detail = $Detail })
    }
    & $addCheck 'Answers of steps 1 to 8' $(if ($draftErrors.Count) { 'Failed' } else { 'Passed' }) $(if ($draftErrors.Count) { "$($draftErrors.Count) error(s)" })
    if ($draftErrors.Count -eq 0) {
        & $addCheck 'Settings per node after the baseline and the chosen profiles' $(if ($nodeErrors.Count) { 'Failed' } else { 'Passed' }) $(if ($nodeErrors.Count) { "$($nodeErrors.Count) error(s)" })
    }
    if (@($stepChoices | Where-Object -FilterScript { -not $_.BuiltIn -and $_.Selected }).Count -gt 0) {
        & $addCheck 'Custom steps of step 9' $(if ($stepErrors.Count) { 'Failed' } else { 'Passed' }) $(if ($stepErrors.Count) { "$($stepErrors.Count) error(s)" })
    }
    & $addCheck 'Policies of the baseline and the chosen profiles' $(if ($violations.Count) { 'Failed' } else { 'Passed' }) $(if ($violations.Count) { "$($violations.Count) violation(s)" })

    foreach ($configuration in $configurations) {
        $node = $state.Nodes | Where-Object -FilterScript { $_['ComputerName'] -eq $configuration.ComputerName } | Select-Object -First 1
        $settings = $configuration.Settings
        $memoryGB = $node['MemoryGB']
        $cores = $node['LogicalCores']
        if (($memoryGB -is [int] -or $memoryGB -is [long]) -and ($settings['maxMemoryMB'] -is [int] -or $settings['maxMemoryMB'] -is [long])) {
            $leftMB = $memoryGB * 1024 - $settings['maxMemoryMB']
            if ($leftMB -lt 2048) {
                & $addCheck "$($configuration.ComputerName): memory left for Windows" 'Warning' "$leftMB MB of $memoryGB GB stay outside SQL Server."
            }
            else {
                & $addCheck "$($configuration.ComputerName): memory left for Windows" 'Passed' "$leftMB MB"
            }
        }
        if (($cores -is [int] -or $cores -is [long]) -and ($settings['maxDop'] -is [int] -or $settings['maxDop'] -is [long]) -and $settings['maxDop'] -gt $cores) {
            & $addCheck "$($configuration.ComputerName): MAXDOP above logical cores" 'Warning' "MAXDOP $($settings['maxDop']) on $cores cores."
        }
    }

    if ($state.Nodes.Count -gt 1) {
        $sizes = @{}
        foreach ($node in $state.Nodes) {
            foreach ($volume in @($node['Volumes'] | Where-Object -FilterScript { $null -ne $_ })) {
                $letter = [string]$volume['Letter']
                if (-not $sizes.ContainsKey($letter)) {
                    $sizes[$letter] = [System.Collections.Generic.List[object]]::new()
                }
                $sizes[$letter].Add($volume['SizeGB'])
            }
        }
        $different = @($sizes.Keys | Where-Object -FilterScript { @($sizes[$_] | Sort-Object -Unique).Count -gt 1 } | Sort-Object)
        & $addCheck 'Same volume sizes on all nodes' $(if ($different.Count) { 'Warning' } else { 'Passed' }) $(if ($different.Count) { "Drive(s) $($different -join ', ') differ in size." })
    }

    $latestVersion = $state.Definition.LatestVersion
    $previous = if ($latestVersion -gt 0) {
        Get-SqlWizardDefinitionVersion -Context $Context -DefinitionId $DefinitionId -Version $latestVersion
    }
    $previousState = if ($previous) {
        [pscustomobject]@{
            Topology   = $previous.Topology
            SqlVersion = $previous.SqlVersion
            Answers    = $previous.Answers
            Layers     = $previous.Layers
            Nodes      = @(foreach ($node in $previous.Nodes) {
                    @{ ComputerName = $node.ComputerName; MemoryGB = $node.MemoryGB; LogicalCores = $node.LogicalCores; Volumes = @($node.Volumes) }
                })
        }
    }
    $changes = @(if ($previousState) {
            Compare-SqlWizardDefinition -Previous $previousState -Current $state
        })
    $changeDetails = @(if ($previousState) {
            Compare-SqlWizardDefinition -Previous $previousState -Current $state -Detail
        })

    $stepRows = @(Compare-SqlWizardStepSelection -Choice $stepChoices -Previous @(if ($previous) { $previous.CustomSteps }))
    # A changed custom step is one row of the change table, like any other setting (owner, 2026-12-23).
    $stepSummary = {
        param ($Version, $Mode, $Pairs)
        (@($Version, $Mode) + @($Pairs) | Where-Object -FilterScript { $_ }) -join ', '
    }
    $stepChanges = @(if ($previous) {
            foreach ($stepRow in @($stepRows | Where-Object -FilterScript { $_.Kind -ne 'Same' })) {
                $before = if ($stepRow.BeforeVersion) { & $stepSummary $stepRow.BeforeVersion $stepRow.BeforeMode @($stepRow.Parameters | Where-Object -FilterScript { $_.Before } | ForEach-Object -Process { "$($_.Name): $($_.Before)" }) } else { '' }
                $after = if ($stepRow.Version) { & $stepSummary $stepRow.Version $stepRow.Mode @($stepRow.Parameters | Where-Object -FilterScript { $_.Value } | ForEach-Object -Process { "$($_.Name): $($_.Value)" }) } else { '' }
                [pscustomobject]@{
                    PSTypeName = 'SqlWizard.Change'
                    Kind       = $stepRow.Kind
                    Name       = "customStep:$($stepRow.Name)"
                    Label      = "Custom step $($stepRow.Name)"
                    Before     = $before
                    After      = $after
                    From       = if ($after) { 'Definition' } else { '' }
                    Note       = "$($stepRow.Phase) $($stepRow.Order)"
                    NoEffect   = ''
                    Winner     = ''
                }
            }
        })
    $changes = @($changes) + $stepChanges
    $changeDetails = @($changeDetails) + $stepChanges
    $errors = @($draftErrors) + @($nodeErrors) + @($stepErrors)
    $requests = @(Get-SqlWizardOwnerTeamRequest -Choice $stepChoices -Configuration $configurations)
    $storedRequests = @(Get-SqlWizardPrerequisiteRequest -Context $Context -DefinitionId $DefinitionId)
    $requestsFile = @(Get-SqlWizardRequestFile -Request $requests -DefinitionName ([string]$state.Definition.Name) -Version $(if ($latestVersion -gt 0 -and $changes.Count -eq 0) { $latestVersion } else { $latestVersion + 1 }) -CustomerName ([string]$state.Definition.CustomerName) | Where-Object -FilterScript { $_.RelativePath -ceq 'prerequisites/requests.md' })
    [pscustomobject]@{
        PSTypeName       = 'SqlWizard.Review'
        Definition       = $state.Definition
        Permission       = $state.Permission
        Source           = $state.Source
        LatestVersion    = $latestVersion
        Errors           = $errors
        Violations       = $violations
        Checks           = $checks.ToArray()
        Configurations   = $configurations
        Sections         = @(Get-SqlWizardReviewSection -Configuration $configurations -Node $state.Nodes -Topology $state.Topology -SqlVersion $state.SqlVersion)
        Changes          = $changes
        ChangeDetails    = $changeDetails
        CustomSteps      = $stepRows
        StepChanges      = $stepChanges.Count
        Requests         = $requests
        RequestsMarkdown = if ($requestsFile.Count -gt 0) { [string]$requestsFile[0].Content } else { '' }
        RequestStatus    = @(Compare-SqlWizardPrerequisiteRequest -Request $requests -Stored $storedRequests)
        LatestSavedAt    = $(if ($previous) { $previous.CreatedAt })
        HasChanges       = ($latestVersion -eq 0 -or $changes.Count -gt 0)
        CanSave          = ($state.Permission -eq 'Author' -and $errors.Count -eq 0 -and $violations.Count -eq 0 -and ($latestVersion -eq 0 -or $changes.Count -gt 0))
    }
}
