BeforeDiscovery {
    $projectPath = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    # Every function that reads step modules or the step cache (plan P18, P19).
    $script:stepFiles = @(Get-ChildItem -Path (Join-Path -Path $projectPath -ChildPath 'source\Private') -Recurse -Include '*.ps1' -File |
            Where-Object -FilterScript { (Get-Content -LiteralPath $_.FullName -Raw) -match 'Step\.CachePath|SampleSteps|StepModule|StepSource' } |
            ForEach-Object -Process { @{ Name = $_.Name; Path = $_.FullName } })
}

Describe 'Step library code never runs step code' -Tag 'QA' {
    It 'Finds the step library files' -TestCases @{ Count = $script:stepFiles.Count } {
        $Count | Should -BeGreaterThan 5
    }

    It '<Name> neither dot-sources, imports, nor invokes step files' -ForEach $script:stepFiles {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        $commands = @($ast.FindAll({ param ($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true))

        $commands | Where-Object -FilterScript { $_.InvocationOperator -eq 'Dot' } | Should -BeNullOrEmpty -Because 'a step module must never be dot-sourced by the app'

        # The call operator may only run a script block written in the same file.
        $scriptBlockVariables = @($ast.FindAll({
                    param ($node)
                    $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $node.Right.Expression -is [System.Management.Automation.Language.ScriptBlockExpressionAst]
                }, $true) | ForEach-Object -Process { $_.Left.VariablePath.UserPath })
        $calls = @($commands | Where-Object -FilterScript { $_.InvocationOperator -eq 'Ampersand' } | ForEach-Object -Process { $_.CommandElements[0] })
        $calls | Where-Object -FilterScript { $_ -isnot [System.Management.Automation.Language.VariableExpressionAst] -or $_.VariablePath.UserPath -notin $scriptBlockVariables } | Should -BeNullOrEmpty

        $names = @($commands | ForEach-Object -Process { $_.GetCommandName() } | Where-Object -FilterScript { $_ })
        $names | Where-Object -FilterScript { $_ -in 'Invoke-Expression', 'iex', 'Invoke-Command', 'Start-Job', 'Start-ThreadJob', 'Add-Type' } | Should -BeNullOrEmpty
        foreach ($import in @($commands | Where-Object -FilterScript { $_.GetCommandName() -in 'Import-Module', 'ipmo' })) {
            $import.Extent.Text | Should -Match '-Name PSScriptAnalyzer\b' -Because 'only PSScriptAnalyzer is imported, never a step module'
        }
    }
}
