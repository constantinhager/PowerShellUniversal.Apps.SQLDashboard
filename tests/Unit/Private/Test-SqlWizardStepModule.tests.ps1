BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardStepModule' -Tag 'Unit' {
    BeforeEach {
        $script:root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
    }

    It 'Accepts a valid module and returns its steps with their manifests' {
        $path = New-SqlWizardTestStepModule -Root $script:root -StepName 'First', 'Second' -ManifestOverride @{ Second = @{ DependsOn = "@('First', 'Instance')" } }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.Errors | Should -BeNullOrEmpty
            $check.IsValid | Should -BeTrue
            $check.ModuleName | Should -Be 'SqlInstallSteps.Test'
            $check.Version | Should -Be '1.0.0'
            $check.Steps.Name | Should -Be @('First', 'Second')
            $check.Steps[1].Manifest['DependsOn'] | Should -Be @('First', 'Instance')
            $check.Steps[0].Functions | Should -Be @('Test-SqlStepFirst', 'Set-SqlStepFirst')
        }
    }

    It 'Refuses a step without its Set function' {
        $path = New-SqlWizardTestStepModule -Root $script:root -Script @{ First = "function Test-SqlStepFirst {`n    param (`$Context)`n    `$true`n}" }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.IsValid | Should -BeFalse
            $check.Steps[0].Errors | Should -Contain 'First.ps1 does not define the function Set-SqlStepFirst.'
        }
    }

    It 'Refuses a step that is not idempotent' {
        $path = New-SqlWizardTestStepModule -Root $script:root -ManifestOverride @{ First = @{ Idempotent = '$false' } }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Test-SqlWizardStepModule -Path $Path).Steps[0].Errors | Should -Contain 'Idempotent is $false: a step must be safe to run again, so the library refuses it.'
        }
    }

    It 'Refuses a script with a parse error and names its line' {
        $path = New-SqlWizardTestStepModule -Root $script:root -Script @{ First = "function Test-SqlStepFirst {`n    if (`$true {`n}" }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.IsValid | Should -BeFalse
            $check.Steps[0].Errors[0] | Should -BeLike 'First.ps1 line *'
        }
    }

    It 'Refuses code outside a function, which would run when the package loads the step' {
        $script = "Remove-Item -Path C:\Temp -Recurse`n`nfunction Test-SqlStepFirst {`n    param (`$Context)`n    `$true`n}`n`nfunction Set-SqlStepFirst {`n    param (`$Context)`n}"
        $path = New-SqlWizardTestStepModule -Root $script:root -Script @{ First = $script }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Test-SqlWizardStepModule -Path $Path).Steps[0].Errors | Should -Contain 'First.ps1 must hold function definitions only; line 1 is code that would run when the package loads the step.'
        }
    }

    It 'Refuses a module with a secret and does not show the secret' {
        $path = New-SqlWizardTestStepModule -Root $script:root
        Add-Content -LiteralPath (Join-Path -Path $path -ChildPath 'Steps\First\README.md') -Value "Use password = 'Pl4nted-Secret' to log in."
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.IsValid | Should -BeFalse
            $check.Errors | Should -Contain 'Secret scan: Steps/First/README.md line 1 looks like PasswordAssignment; a step module must not hold a secret.'
            ($check.Errors -join ' ') | Should -Not -BeLike '*Pl4nted*'
        }
    }

    It 'Refuses a DependsOn cycle and a dependency that does not exist' {
        $path = New-SqlWizardTestStepModule -Root $script:root -StepName 'First', 'Second', 'Third' -ManifestOverride @{
            First  = @{ DependsOn = "@('Second')" }
            Second = @{ DependsOn = "@('First')" }
            Third  = @{ DependsOn = "@('Missing')" }
        }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.Errors | Should -Contain 'DependsOn has a cycle: First -> Second -> First.'
            ($check.Steps | Where-Object -Property Name -EQ 'Third').Errors | Should -Contain 'DependsOn names Missing, which is neither a step of this module nor a built-in step.'
        }
    }

    It 'Refuses missing and unknown manifest values' {
        $path = New-SqlWizardTestStepModule -Root $script:root -ManifestOverride @{ First = @{ Owner = $null; Phase = "'Sometime'"; Scope = "'Everywhere'"; Topologies = "@('Mainframe')"; ExecutionModes = "@('Handoff')"; RequestTemplate = $null; Order = '0' } }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $errors = (Test-SqlWizardStepModule -Path $Path).Steps[0].Errors
            $errors | Should -Contain 'The manifest field Owner is missing.'
            $errors | Should -Contain 'Phase ''Sometime'' must be one of PreInstall, Cluster, Install, HighAvailability, PostInstall, Validate.'
            $errors | Should -Contain 'Scope ''Everywhere'' must be one of EveryNode, FirstNode, Cluster.'
            $errors | Should -Contain 'Topologies must name at least one of Standalone, FCI, AG, AGOnFCI.'
            $errors | Should -Contain 'A step with the mode Handoff needs a RequestTemplate, the text of the request to the owner team.'
            $errors | Should -Contain 'Order must be a whole number from 1 to 999.'
        }
    }

    It 'Refuses a step whose name differs from its folder and a parameter of an unknown type' {
        $path = New-SqlWizardTestStepModule -Root $script:root -ManifestOverride @{ First = @{ Name = "'Other'"; Parameters = "@(@{ Name = 'Size'; Type = 'decimal' })" } }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $errors = (Test-SqlWizardStepModule -Path $Path).Steps[0].Errors
            $errors | Should -Contain 'Name ''Other'' must equal the folder name ''First''.'
            $errors | Should -Contain 'Parameter Size: Type must be one of string, string[], int, bool.'
        }
    }

    It 'Refuses a folder without a module manifest or steps' {
        $null = New-Item -Path $script:root -ItemType Directory -Force
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:root } -ScriptBlock {
            param ($Path)
            $check = Test-SqlWizardStepModule -Path $Path
            $check.IsValid | Should -BeFalse
            $check.Errors | Should -Contain 'The folder must hold exactly one module manifest named SqlInstallSteps.<Name>.psd1.'
            $check.Errors | Should -Contain 'The module has no step: it needs a folder Steps\<Name> with step.psd1 and <Name>.ps1.'
        }
    }

    It 'Records analyzer errors as refusals and analyzer warnings as warnings' {
        $script = "function Test-SqlStepFirst {`n    param (`$Context)`n    `$global:seen = `$true`n    `$true`n}`n`nfunction Set-SqlStepFirst {`n    param (`$Context, [string]`$Username, [string]`$Password)`n}"
        $path = New-SqlWizardTestStepModule -Root $script:root -Script @{ First = $script }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $step = (Test-SqlWizardStepModule -Path $Path).Steps[0]
            ($step.Warnings -join ' ') | Should -BeLike '*PSAvoidGlobalVars*'
            ($step.Errors -join ' ') | Should -BeLike '*PSAvoidUsingUsernameAndPasswordParams*'
        }
    }

    It 'Never runs code of the module it checks' {
        $marker = Join-Path -Path $TestDrive -ChildPath 'ran.txt'
        $script = "function Test-SqlStepFirst {`n    param (`$Context)`n    Set-Content -Path '$marker' -Value 1`n}`n`nfunction Set-SqlStepFirst {`n    param (`$Context)`n    Set-Content -Path '$marker' -Value 1`n}"
        $path = New-SqlWizardTestStepModule -Root $script:root -Script @{ First = $script }
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $null = Test-SqlWizardStepModule -Path $Path
        }
        $marker | Should -Not -Exist
        Get-Command -Name 'Test-SqlStepFirst' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'Validates the sample module that ships with the app' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $path = Join-Path -Path (Get-Module -Name 'PowerShellUniversal.Apps.SQLDashboard').ModuleBase -ChildPath 'Data\SampleSteps\SqlInstallSteps.Sample\1.0.0'
            $check = Test-SqlWizardStepModule -Path $path
            @($check.Errors) + @($check.Steps.Errors) | Should -BeNullOrEmpty
            @($check.Steps.Warnings) | Should -BeNullOrEmpty
            $check.Steps.Name | Should -Be @('MarkerFile')
        }
    }
}
