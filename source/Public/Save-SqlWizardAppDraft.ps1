function Save-SqlWizardAppDraft {
    <#
    .SYNOPSIS
        Saves the input of one wizard step to the user's draft and checks that step.

    .DESCRIPTION
        Called from the wizard page; the user comes from the app's $User and
        $Roles, never from a parameter. Converts the raw input of the step
        (ConvertTo-SqlWizardStepValue), merges it into the user's draft, and
        saves the draft with the wizard step to show next, even when the input
        has errors, so nothing typed is lost. Then checks the step with
        Test-SqlWizardDefinition and returns the result: Valid and the list
        of Errors, each with Step, Field, and Message. Needs the Author
        permission on the definition's customer.

    .PARAMETER DefinitionId
        ID of the install definition.

    .PARAMETER Step
        Wizard step the input belongs to: 1 to 6, or 8.

    .PARAMETER Value
        Raw input of the step, as Get-SqlWizardAppStepInput reads it from the
        page.

    .PARAMETER CurrentStep
        Wizard step to record in the draft, so the user returns to it later.
        Defaults to the step that was saved.

    .PARAMETER NextStep
        Wizard step to record only when the saved step is valid; otherwise the
        saved step is recorded, so the user returns to the step to fix. The
        Next button uses it.

    .EXAMPLE
        $result = Save-SqlWizardAppDraft -DefinitionId $id -Step 1 -Value (Get-SqlWizardAppStepInput -Step 1 -NodeCount 2) -NextStep 2

        Saves step 1 and records step 2 when step 1 is valid; $result.Errors lists what to fix.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Current')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(Mandatory)]
        [ValidateSet(1, 2, 3, 4, 5, 6, 8)]
        [int]
        $Step,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Value,

        [Parameter(ParameterSetName = 'Current')]
        [ValidateRange(1, 11)]
        [int]
        $CurrentStep,

        [Parameter(Mandatory, ParameterSetName = 'Next')]
        [ValidateRange(1, 11)]
        [int]
        $NextStep
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    if ($state.Permission -ne 'Author') {
        throw [System.UnauthorizedAccessException]::new("You can view install definition $($state.Definition.Name), but only an Author of its customer can change it.")
    }

    $document = @{
        topology   = $state.Topology
        sqlVersion = $state.SqlVersion
        nodes      = @($state.Nodes)
        answers    = $state.Answers
        profiles   = @($state.ProfileIds)
    }
    $profileErrors = @()
    # An answer an earlier app version wrote but no step offers any more (toolsPath, 2026-12-17) cannot be
    # changed in the wizard and would fail Review, so a save drops it.
    $knownAnswers = @(Get-SqlWizardAnswerName)
    foreach ($name in @($document.answers.Keys)) {
        if ($name -cnotin $knownAnswers) {
            $document.answers.Remove($name)
        }
    }
    $stepValues = ConvertTo-SqlWizardStepValue -Step $Step -Value $Value
    foreach ($name in $stepValues.Keys) {
        if ($name -eq 'nodes') {
            # Step 1 does not carry volumes: keep them for a node with the same name, otherwise at the same position.
            $oldNodes = @($document.nodes)
            $document.nodes = @(for ($index = 0; $index -lt @($stepValues.nodes).Count; $index++) {
                    $newNode = @($stepValues.nodes)[$index]
                    $oldNode = $oldNodes | Where-Object -FilterScript { $_['ComputerName'] -and $_['ComputerName'] -eq $newNode['ComputerName'] } | Select-Object -First 1
                    if (-not $oldNode -and $index -lt $oldNodes.Count) {
                        $oldNode = $oldNodes[$index]
                    }
                    $newNode['Volumes'] = @(if ($oldNode) { $oldNode['Volumes'] | Where-Object -FilterScript { $null -ne $_ } })
                    $newNode
                })
        }
        elseif ($name -eq 'nodeVolumes') {
            $nodeVolumes = @($stepValues.nodeVolumes)
            for ($index = 0; $index -lt @($document.nodes).Count -and $index -lt $nodeVolumes.Count; $index++) {
                @($document.nodes)[$index]['Volumes'] = @($nodeVolumes[$index])
            }
        }
        elseif ($name -in 'topology', 'sqlVersion') {
            $document[$name] = $stepValues[$name]
        }
        elseif ($name -eq 'profiles') {
            # Keeps only profiles of the customer, one per layer (phase 2 plan P33).
            $chosenLayers = Get-SqlWizardDefinitionLayer -Context $context -CustomerId $state.Definition.CustomerId -ProfileId @($stepValues.profiles)
            $document.profiles = @($chosenLayers.Profiles.ProfileId)
            if ($chosenLayers.Ignored.Count -gt 0) {
                $profileErrors = @([pscustomobject]@{
                        PSTypeName = 'SqlWizard.ValidationError'
                        Step       = 1
                        Field      = 'Profiles'
                        Message    = 'A chosen profile no longer exists, or two chosen profiles share a layer. Choose the profiles again.'
                    })
            }
        }
        elseif ($null -eq $stepValues[$name]) {
            $document.answers.Remove($name)
        }
        else {
            $document.answers[$name] = $stepValues[$name]
        }
    }

    $testParameters = @{
        Topology            = [string]$document.topology
        SqlVersion          = [string]$document.sqlVersion
        Answers             = $document.answers
        Node                = @($document.nodes)
        SupportedSqlVersion = @((Get-SqlWizardSqlVersion -Context $context).Version)
        Step                = $Step
    }
    $errors = @(Test-SqlWizardDefinition @testParameters) + $profileErrors

    $recordedStep = if ($PSCmdlet.ParameterSetName -eq 'Next') {
        if ($errors.Count -eq 0) { $NextStep } else { $Step }
    }
    elseif ($PSBoundParameters.ContainsKey('CurrentStep')) {
        $CurrentStep
    }
    else {
        $Step
    }
    if ($PSCmdlet.ShouldProcess($state.Definition.Name, "Save wizard step $Step to the draft")) {
        Set-SqlWizardDefinitionDraft -Context $context -DefinitionId $DefinitionId -CurrentStep $recordedStep -Answers $document -Confirm:$false
    }

    [pscustomobject]@{
        PSTypeName = 'SqlWizard.StepResult'
        Step       = $Step
        Valid      = $errors.Count -eq 0
        Errors     = $errors
    }
}
