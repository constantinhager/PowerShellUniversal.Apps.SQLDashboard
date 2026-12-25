BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardStepSelection' -Tag 'Unit' {
    BeforeAll {
        $script:newChoice = {
            param ([hashtable]$Override = @{})
            $choice = @{
                BuiltIn        = $false
                Id             = 'v1'
                Name           = 'First'
                Version        = '1.0.0'
                Applicable     = $true
                Choosable      = $true
                Reason         = $null
                Selected       = $true
                Mode           = 'Execute'
                ExecutionModes = [string[]]@('Execute', 'Handoff')
                Parameters     = @(
                    @{ Name = 'Text'; Type = 'string'; Required = $false }
                    @{ Name = 'Count'; Type = 'int'; Required = $true; Label = 'How many' }
                    @{ Name = 'Paths'; Type = 'string[]'; Required = $false }
                    @{ Name = 'Force'; Type = 'bool'; Required = $false }
                )
                Values         = @{ Count = 2 }
                DependsOn      = [string[]]@()
                NewerVersion   = $null
            }
            foreach ($key in $Override.Keys) {
                $choice[$key] = $Override[$key]
            }
            [pscustomobject]$choice
        }
    }

    It 'Accepts a valid choice and ignores steps that are not ticked' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ NewChoice = $script:newChoice } -ScriptBlock {
            param ($NewChoice)
            $choices = @(
                & $NewChoice @{ Values = @{ Count = 2; Text = 'a'; Paths = [string[]]@('C:\x'); Force = $true } }
                & $NewChoice @{ Id = 'v2'; Name = 'Other'; Selected = $false; Values = @{} }
                [pscustomobject]@{ BuiltIn = $true; Name = 'Instance' }
            )
            Test-SqlWizardStepSelection -Choice $choices | Should -BeNullOrEmpty
        }
    }

    It 'Reports a missing required value, a wrong type, an unknown parameter, and a mode the step does not offer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ NewChoice = $script:newChoice } -ScriptBlock {
            param ($NewChoice)
            $errors = @(Test-SqlWizardStepSelection -Choice @(& $NewChoice @{ Mode = 'Verify'; Values = @{ Force = 'maybe'; Extra = 'x' } }))
            $errors.Step | Should -Be @(9, 9, 9, 9)
            $errors.Field | Select-Object -Unique | Should -Be 'First'
            $errors.Message | Should -Contain "The step offers the modes Execute, Handoff, not 'Verify'."
            $errors.Message | Should -Contain "The step has no parameter 'Extra'."
            $errors.Message | Should -Contain 'How many is required.'
            $errors.Message | Should -Contain 'Force must be yes or no.'
            (Test-SqlWizardStepSelection -Choice @(& $NewChoice @{ Values = @{ Count = 'two' } })).Message | Should -Be 'How many must be a whole number.'
        }
    }

    It 'Blocks a retired step, a step for another topology, two versions of one step, and a missing dependency (P39, P40)' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ NewChoice = $script:newChoice } -ScriptBlock {
            param ($NewChoice)
            (Test-SqlWizardStepSelection -Choice @(& $NewChoice @{ Choosable = $false; Reason = 'Version 1.0.0 is retired.'; NewerVersion = '1.1.0' })).Message | Should -Be 'Version 1.0.0 is retired. Untick the step or use version 1.1.0.'
            (Test-SqlWizardStepSelection -Choice @(& $NewChoice @{ Applicable = $false; Reason = 'Only for the topologies FCI; this definition is Standalone.' })).Message | Should -Be 'Only for the topologies FCI; this definition is Standalone. Untick the step.'
            (Test-SqlWizardStepSelection -Choice @((& $NewChoice), (& $NewChoice @{ Id = 'v2'; Version = '1.1.0' }))).Message | Should -Be 'Versions 1.0.0 and 1.1.0 are both chosen; keep one.'
            $dependent = & $NewChoice @{ DependsOn = [string[]]@('Instance', 'Base', 'Unknown') }
            $base = & $NewChoice @{ Id = 'v3'; Name = 'Base'; Selected = $false }
            $messages = @(Test-SqlWizardStepSelection -Choice @($dependent, $base, [pscustomobject]@{ BuiltIn = $true; Name = 'Instance' })).Message
            $messages | Should -Be @('The step needs Base; tick it as well.', 'The step needs Unknown; the customer has not enabled it.')
        }
    }

    It 'Refuses a dependency cycle once, and a dependency that runs after the step (P39)' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ NewChoice = $script:newChoice } -ScriptBlock {
            param ($NewChoice)
            $a = & $NewChoice @{ Id = 'a'; Name = 'Alpha'; Phase = 'PostInstall'; PhaseIndex = 4; Order = 10; DependsOn = [string[]]@('Beta') }
            $b = & $NewChoice @{ Id = 'b'; Name = 'Beta'; Phase = 'PostInstall'; PhaseIndex = 4; Order = 20; DependsOn = [string[]]@('Alpha') }
            (Test-SqlWizardStepSelection -Choice @($a, $b)).Message | Should -Be 'The steps depend on each other in a cycle: Alpha -> Beta -> Alpha. Untick one of them.'
            $b.DependsOn = [string[]]@()
            (Test-SqlWizardStepSelection -Choice @($a, $b)).Message | Should -Be 'The step needs Beta, which runs after it (PostInstall 20); a step it depends on must run first.'
            $a.Order = 30
            Test-SqlWizardStepSelection -Choice @($a, $b) | Should -BeNullOrEmpty
        }
    }

    It 'Names the profile when the mode it sets for the team is one the step does not offer (P44)' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ NewChoice = $script:newChoice } -ScriptBlock {
            param ($NewChoice)
            $locked = & $NewChoice @{ Mode = 'Verify'; ModeLocked = $true; ModeOrigin = 'Environment Prod'; OwnerTeam = 'AD' }
            (Test-SqlWizardStepSelection -Choice @($locked)).Message | Should -Be 'The profile Environment Prod sets the team AD to Verify, and the step offers only Execute, Handoff. Untick the step, or change the mode in the profile.'
        }
    }
}
