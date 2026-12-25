function Test-SqlWizardStepModule {
    <#
    .SYNOPSIS
        Checks a step module folder without running any of its code.

    .DESCRIPTION
        Validates a step module before the step library imports it (plan
        P18). The module manifest and every Steps\<Name>\step.psd1 are read
        with Import-PowerShellDataFile, which accepts data only. Each step
        script is checked with the PowerShell parser and PSScriptAnalyzer,
        and the whole folder with the secret scan of the package generator.
        No file of the module is imported, dot-sourced, or run.

        A step must have every required manifest field with an allowed
        value, Idempotent = $true, a script <Name>.ps1 without parse errors
        that defines Test-SqlStep<Name> and Set-SqlStep<Name> and holds
        nothing but function definitions, no PSScriptAnalyzer error, and a
        DependsOn that names steps of the same module or built-in steps
        without a cycle. A Handoff step needs a RequestTemplate.

        Returns the module name and version, one entry per step with its
        manifest and findings, the module-wide errors, and IsValid. An
        error refuses the import; a warning is shown but does not.

    .PARAMETER Path
        Folder of the module, the one that holds <Module>.psd1.

    .PARAMETER SkipAnalyzer
        Skips PSScriptAnalyzer when it is not installed, for the sample module
        that ships with the app and is analyzed by its build. Any other
        module needs PSScriptAnalyzer on the PSU host.

    .EXAMPLE
        Test-SqlWizardStepModule -Path C:\Temp\Import\SqlInstallSteps.Lab\1.0.0

        Returns the findings for every step of SqlInstallSteps.Lab 1.0.0.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter()]
        [switch]
        $SkipAnalyzer
    )

    $rule = Get-SqlWizardStepManifestRule
    $rootPath = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    $moduleErrors = [System.Collections.Generic.List[string]]::new()
    $moduleWarnings = [System.Collections.Generic.List[string]]::new()
    $steps = [System.Collections.Generic.List[object]]::new()

    $manifestFile = @(Get-ChildItem -LiteralPath $rootPath -Filter '*.psd1' -File -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.BaseName -match $rule.ModuleNamePattern })
    $moduleName = $null
    $moduleVersion = $null
    if ($manifestFile.Count -ne 1) {
        $moduleErrors.Add('The folder must hold exactly one module manifest named SqlInstallSteps.<Name>.psd1.')
    }
    else {
        $moduleName = $manifestFile[0].BaseName
        try {
            $moduleManifest = Import-PowerShellDataFile -LiteralPath $manifestFile[0].FullName -ErrorAction Stop
            $moduleVersion = [string]$moduleManifest['ModuleVersion']
            if ($moduleVersion -notmatch $rule.VersionPattern) {
                $moduleErrors.Add("ModuleVersion '$moduleVersion' must have three numbers, for example 1.0.0.")
            }
        }
        catch {
            $moduleErrors.Add("The module manifest cannot be read as data: $($_.Exception.Message)")
        }
    }

    $stepsPath = Join-Path -Path $rootPath -ChildPath 'Steps'
    $stepFolders = @(Get-ChildItem -LiteralPath $stepsPath -Directory -ErrorAction SilentlyContinue | Sort-Object -Property Name)
    if ($stepFolders.Count -eq 0) {
        $moduleErrors.Add('The module has no step: it needs a folder Steps\<Name> with step.psd1 and <Name>.ps1.')
    }

    $analyzerReady = $false
    if (-not $SkipAnalyzer -or (Get-Module -Name PSScriptAnalyzer -ListAvailable)) {
        $minimum = (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'Data\AppDependencies.psd1')).PSScriptAnalyzer.MinimumVersion
        try {
            Import-Module -Name PSScriptAnalyzer -MinimumVersion $minimum -ErrorAction Stop
            $analyzerReady = $true
        }
        catch {
            $moduleErrors.Add("PSScriptAnalyzer $minimum or later is not installed on the PSU host; install it next to the app module to import step modules.")
        }
    }
    else {
        $moduleWarnings.Add('PSScriptAnalyzer is not installed; the sample module was checked by its build instead.')
    }

    foreach ($folder in $stepFolders) {
        $errors = [System.Collections.Generic.List[string]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()
        $manifest = $null
        $manifestPath = Join-Path -Path $folder.FullName -ChildPath 'step.psd1'
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            $errors.Add('step.psd1 is missing.')
        }
        else {
            try {
                $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
            }
            catch {
                $errors.Add("step.psd1 cannot be read as data: $($_.Exception.Message)")
            }
        }

        if ($manifest) {
            foreach ($field in $rule.RequiredFields) {
                if (-not $manifest.ContainsKey($field) -or $null -eq $manifest[$field] -or ($manifest[$field] -is [string] -and [string]::IsNullOrWhiteSpace($manifest[$field]))) {
                    $errors.Add("The manifest field $field is missing.")
                }
            }
            $name = [string]$manifest['Name']
            if ($name -and $name -cne $folder.Name) {
                $errors.Add("Name '$name' must equal the folder name '$($folder.Name)'.")
            }
            if ($name -and $name -notmatch $rule.StepNamePattern) {
                $errors.Add("Name '$name' must start with a letter and hold letters and digits only.")
            }
            if ($manifest['Version'] -and [string]$manifest['Version'] -notmatch $rule.VersionPattern) {
                $errors.Add("Version '$($manifest['Version'])' must have three numbers, for example 1.0.0.")
            }
            if ($manifest['Phase'] -and [string]$manifest['Phase'] -cnotin $rule.Phases) {
                $errors.Add("Phase '$($manifest['Phase'])' must be one of $($rule.Phases -join ', ').")
            }
            if ($manifest.ContainsKey('Order') -and -not ($manifest['Order'] -is [int] -and $manifest['Order'] -ge 1 -and $manifest['Order'] -le 999)) {
                $errors.Add('Order must be a whole number from 1 to 999.')
            }
            if ($manifest['Scope'] -and [string]$manifest['Scope'] -cnotin $rule.Scopes) {
                $errors.Add("Scope '$($manifest['Scope'])' must be one of $($rule.Scopes -join ', ').")
            }
            $unknownTopologies = @(@($manifest['Topologies']) | Where-Object -FilterScript { $null -ne $_ -and [string]$_ -cnotin $rule.Topologies })
            if ($manifest.ContainsKey('Topologies') -and (@($manifest['Topologies']).Count -eq 0 -or $unknownTopologies.Count -gt 0)) {
                $errors.Add("Topologies must name at least one of $($rule.Topologies -join ', ').")
            }
            if ($manifest.ContainsKey('Idempotent') -and $manifest['Idempotent'] -isnot [bool]) {
                $errors.Add('Idempotent must be $true.')
            }
            elseif ($manifest.ContainsKey('Idempotent') -and -not $manifest['Idempotent']) {
                $errors.Add('Idempotent is $false: a step must be safe to run again, so the library refuses it.')
            }
            if ($manifest.ContainsKey('RequiresReboot') -and $manifest['RequiresReboot'] -isnot [bool]) {
                $errors.Add('RequiresReboot must be $true or $false.')
            }
            $modes = @($manifest['ExecutionModes'] | Where-Object -FilterScript { $null -ne $_ })
            if ($manifest.ContainsKey('ExecutionModes') -and ($modes.Count -eq 0 -or @($modes | Where-Object -FilterScript { [string]$_ -cnotin $rule.ExecutionModes }).Count -gt 0)) {
                $errors.Add("ExecutionModes must name at least one of $($rule.ExecutionModes -join ', ').")
            }
            if ('Handoff' -cin $modes -and [string]::IsNullOrWhiteSpace([string]$manifest['RequestTemplate'])) {
                $errors.Add('A step with the mode Handoff needs a RequestTemplate, the text of the request to the owner team.')
            }
            foreach ($parameter in @($manifest['Parameters'] | Where-Object -FilterScript { $null -ne $_ })) {
                if ($parameter -isnot [System.Collections.IDictionary] -or [string]$parameter['Name'] -notmatch '^[A-Za-z][A-Za-z0-9]{0,63}$') {
                    $errors.Add('Every parameter needs a Name of letters and digits.')
                    continue
                }
                if ([string]$parameter['Type'] -cnotin $rule.ParameterTypes) {
                    $errors.Add("Parameter $($parameter['Name']): Type must be one of $($rule.ParameterTypes -join ', ').")
                }
                if ($parameter.Contains('Required') -and $parameter['Required'] -isnot [bool]) {
                    $errors.Add("Parameter $($parameter['Name']): Required must be `$true or `$false.")
                }
            }
        }

        $functions = @()
        $scriptPath = Join-Path -Path $folder.FullName -ChildPath "$($folder.Name).ps1"
        if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
            $errors.Add("The script $($folder.Name).ps1 is missing.")
        }
        else {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
            if (@($parseErrors).Count -gt 0) {
                foreach ($parseError in $parseErrors) {
                    $errors.Add("$($folder.Name).ps1 line $($parseError.Extent.StartLineNumber): $($parseError.Message)")
                }
            }
            else {
                $functions = @($ast.EndBlock.Statements | Where-Object -FilterScript { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } | ForEach-Object -Process { $_.Name })
                foreach ($verb in 'Test', 'Set') {
                    if ("$verb-SqlStep$($folder.Name)" -notin $functions) {
                        $errors.Add("$($folder.Name).ps1 does not define the function $verb-SqlStep$($folder.Name).")
                    }
                }
                # The package dot-sources the script, so code outside a function would run at load time.
                $otherStatements = @($ast.EndBlock.Statements | Where-Object -FilterScript { $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst] })
                if ($otherStatements.Count -gt 0 -or $ast.ParamBlock -or $ast.BeginBlock -or $ast.ProcessBlock -or @($ast.UsingStatements).Count -gt 0) {
                    $errors.Add("$($folder.Name).ps1 must hold function definitions only; line $(@($otherStatements | ForEach-Object -Process { $_.Extent.StartLineNumber } | Select-Object -First 1)) is code that would run when the package loads the step.")
                }
                if ($analyzerReady) {
                    foreach ($finding in @(Invoke-ScriptAnalyzer -Path $scriptPath -Severity Error, Warning)) {
                        $text = "$($folder.Name).ps1 line $($finding.Line): $($finding.RuleName): $($finding.Message)"
                        if ([string]$finding.Severity -eq 'Error') { $errors.Add($text) } else { $warnings.Add($text) }
                    }
                }
            }
        }

        $steps.Add([pscustomobject]@{
                PSTypeName = 'SqlWizard.StepCheck'
                Name       = $folder.Name
                Path       = $folder.FullName
                Manifest   = $manifest
                Functions  = [string[]]$functions
                Errors     = [string[]]$errors.ToArray()
                Warnings   = [string[]]$warnings.ToArray()
            })
    }

    # DependsOn: steps of this module or built-in steps, without a cycle.
    $stepNames = @($steps | ForEach-Object -Process { $_.Name })
    $edges = @{}
    foreach ($step in $steps) {
        $dependencies = @(if ($step.Manifest) { @($step.Manifest['DependsOn']) | Where-Object -FilterScript { $_ } | ForEach-Object -Process { [string]$_ } })
        $edges[$step.Name] = @($dependencies | Where-Object -FilterScript { $_ -in $stepNames })
        $unknown = @($dependencies | Where-Object -FilterScript { $_ -notin $stepNames -and $_ -notin $rule.BuiltInSteps })
        if ($unknown.Count -gt 0) {
            $step.Errors = [string[]]@($step.Errors) + "DependsOn names $($unknown -join ', '), which is neither a step of this module nor a built-in step."
        }
    }
    $state = @{}
    $visit = $null
    $visit = {
        param ([string]$Name, [string[]]$Trail)
        if ($state[$Name] -eq 'Done') { return $null }
        if ($state[$Name] -eq 'Open') { return @($Trail + $Name) }
        $state[$Name] = 'Open'
        foreach ($next in $edges[$Name]) {
            $cycle = & $visit $next @($Trail + $Name)
            if ($cycle) { return $cycle }
        }
        $state[$Name] = 'Done'
        $null
    }
    foreach ($stepName in $stepNames) {
        $cycle = & $visit $stepName @()
        if ($cycle) {
            $start = [array]::IndexOf($cycle, $cycle[-1])
            $moduleErrors.Add("DependsOn has a cycle: $(@($cycle[$start..($cycle.Count - 1)]) -join ' -> ').")
            break
        }
    }

    foreach ($finding in @(Find-SqlWizardSecret -Path $rootPath)) {
        $moduleErrors.Add("Secret scan: $($finding.File) line $($finding.Line) looks like $($finding.Rule); a step module must not hold a secret.")
    }

    $isValid = $moduleErrors.Count -eq 0 -and @($steps | Where-Object -FilterScript { $_.Errors.Count -gt 0 }).Count -eq 0
    [pscustomobject]@{
        PSTypeName = 'SqlWizard.StepModuleCheck'
        ModuleName = $moduleName
        Version    = $moduleVersion
        Path       = $rootPath
        Steps      = $steps.ToArray()
        Errors     = [string[]]$moduleErrors.ToArray()
        Warnings   = [string[]]$moduleWarnings.ToArray()
        IsValid    = $isValid
    }
}
