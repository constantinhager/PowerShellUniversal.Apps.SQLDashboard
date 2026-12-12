New-UDPage -Name 'Spike S1 Stepper' -Url '/spike-s1-stepper' -Content {
    # Spike only: the draft lives in the server cache per user; WP1 stores drafts in SQLite.
    if (-not $Cache:SpikeStepperDraft) {
        $Cache:SpikeStepperDraft = [hashtable]::Synchronized(@{})
    }

    $draft = $Cache:SpikeStepperDraft[$User]

    New-UDTypography -Text 'Spike S1 test 2: wizard stepper' -Variant 'h5'
    New-UDTypography -Text "Saved draft: $(if ($draft) { "step $($draft.Step), saved $($draft.SavedAt), last validation $($draft.ValidationMs) ms" } else { 'none' })"

    New-UDButton -Text 'Clear draft' -OnClick {
        $Cache:SpikeStepperDraft.Remove($User)
        Show-UDToast -Message 'Draft cleared. Reload the page.'
    }

    $stepperParameters = @{
        NonLinear  = $true
        ActiveStep = if ($draft) { $draft.Step } else { 0 }
    }

    New-UDStepper @stepperParameters -Steps {
        New-UDStep -Label 'Topology' -OnLoad {
            $saved = $Cache:SpikeStepperDraft[$User].Context
            $topology = if ($EventData.Context.topology) { $EventData.Context.topology } elseif ($saved.topology) { $saved.topology } else { 'Standalone' }

            New-UDSelect -Id 'topology' -Label 'Topology' -DefaultValue $topology -Option {
                New-UDSelectOption -Name 'Standalone' -Value 'Standalone'
                New-UDSelectOption -Name 'Availability group' -Value 'AG'
            }
        }

        New-UDStep -Label 'Cluster (not for standalone)' -OnLoad {
            $saved = $Cache:SpikeStepperDraft[$User].Context
            $clusterName = if ($EventData.Context.clusterName) { $EventData.Context.clusterName } else { $saved.clusterName }

            New-UDTextbox -Id 'clusterName' -Label 'Cluster name' -Value $clusterName
        }

        New-UDStep -Label 'Instance' -OnLoad {
            $saved = $Cache:SpikeStepperDraft[$User].Context
            $instanceName = if ($EventData.Context.instanceName) { $EventData.Context.instanceName } else { $saved.instanceName }

            New-UDTextbox -Id 'instanceName' -Label 'Instance name (letter first, up to 16 letters, digits, or _)' -Value $instanceName
        }
    } -OnValidateStep {
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $context = $EventData.Context
        $currentStep = [int]$EventData.CurrentStep

        $validationError = switch ($currentStep) {
            1 {
                if ($context.topology -ne 'Standalone' -and [string]::IsNullOrWhiteSpace($context.clusterName)) {
                    'A cluster name is required for an availability group.'
                }
            }
            2 {
                if ($context.instanceName -notmatch '^[A-Za-z][A-Za-z0-9_]{0,15}$') {
                    'The instance name must start with a letter and have up to 16 letters, digits, or underscores.'
                }
            }
        }

        if ($validationError) {
            New-UDValidationResult -ValidationError $validationError
            return
        }

        $nextStep = if ($currentStep -eq 0 -and $context.topology -eq 'Standalone') { 2 } else { [Math]::Min($currentStep + 1, 2) }

        $stopwatch.Stop()
        $Cache:SpikeStepperDraft[$User] = @{
            Step         = $nextStep
            Context      = $context
            SavedAt      = [datetime]::Now.ToString('HH:mm:ss')
            ValidationMs = $stopwatch.Elapsed.TotalMilliseconds
        }

        if ($currentStep -eq 2) {
            New-UDValidationResult -Valid
        }
        else {
            New-UDValidationResult -Valid -ActiveStep $nextStep
        }
    } -OnFinish {
        $Cache:SpikeStepperDraft.Remove($User)
        New-UDTypography -Text 'Finished. Draft removed. Submitted state:' -Variant 'h6'
        New-UDElement -Tag 'pre' -Content { $Body }
    }
}
