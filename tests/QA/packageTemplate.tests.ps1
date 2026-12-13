BeforeDiscovery {
    $templatePath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\source\PackageTemplate' | Convert-Path
    $templateFiles = foreach ($file in Get-ChildItem -Path $templatePath -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1') {
        @{ Name = $file.FullName.Substring($templatePath.Length + 1); Path = $file.FullName }
    }
}

BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
    $script:templatePath = Join-Path -Path $PSScriptRoot -ChildPath '..\..\source\PackageTemplate' | Convert-Path

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Package template quality' -Tags 'TestQuality' {
    It 'Should pass Script Analyzer for <Name>' -ForEach $templateFiles -Skip:(-not (Get-Command -Name Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
        $pssaResult = Invoke-ScriptAnalyzer -Path $Path
        $report = $pssaResult | Format-Table -AutoSize | Out-String -Width 110
        $pssaResult | Should -BeNullOrEmpty -Because "some rule triggered.`r`n`r`n $report"
    }

    It 'Should parse every template file' {
        $findings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:templatePath } -ScriptBlock {
            param ($Path)
            Test-SqlWizardPackageSyntax -Path $Path
        }

        $findings | Should -BeNullOrEmpty
    }

    It 'Should hold no secret in any template file' {
        $findings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:templatePath } -ScriptBlock {
            param ($Path)
            Find-SqlWizardSecret -Path $Path
        }

        $findings | Should -BeNullOrEmpty
    }

    It 'Should keep template files ASCII so their bytes never depend on an encoding' {
        $nonAscii = Get-ChildItem -LiteralPath $script:templatePath -Recurse -File |
            Where-Object -FilterScript { @([System.IO.File]::ReadAllBytes($_.FullName) | Where-Object -FilterScript { $_ -gt 127 }).Count -gt 0 }

        $nonAscii.Name | Should -BeNullOrEmpty
    }

    It 'Should require at least the PSFramework version the package requires' {
        $packagePins = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:templatePath -ChildPath '..\Data\PackageDependencies.psd1')
        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:templatePath -ChildPath 'Modules\SqlInstall\SqlInstall.psd1')

        $requirement = $manifest.RequiredModules | Where-Object -FilterScript { $_.ModuleName -eq 'PSFramework' }
        $requirement.ModuleVersion | Should -Be $packagePins.PSFramework.MinimumVersion
    }

    It 'Should call dbatools commands only with parameters the newest installed dbatools has' {
        $minimumVersion = [version](Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:templatePath -ChildPath '..\Data\PackageDependencies.psd1')).dbatools.MinimumVersion
        $dbatoolsVersion = Get-Module -Name 'dbatools' -ListAvailable | Where-Object -FilterScript { $_.Version -ge $minimumVersion } | Sort-Object -Property Version -Descending | Select-Object -First 1 -ExpandProperty Version
        if (-not $dbatoolsVersion) {
            Set-ItResult -Skipped -Because "no dbatools $minimumVersion or later is installed; RequiredModules.psd1 lists it for this test"
            return
        }

        # dbatools loads many assemblies, so the check runs in its own process.
        $checkScript = Join-Path -Path $TestDrive -ChildPath 'Test-DbatoolsCall.ps1'
        Set-Content -LiteralPath $checkScript -Value @'
param ($TemplatePath, $Version)
Import-Module -Name dbatools -RequiredVersion $Version -ErrorAction Stop
# Splatted hashtables of the template and the parameters they carry.
$splatKeys = @{ credential = @('Credential'); 'script:credentialParameter' = @('Credential'); toolParameters = @('SqlInstance', 'Database', 'EnableException', 'Confirm') }
foreach ($file in Get-ChildItem -Path $TemplatePath -Recurse -Include '*.ps1', '*.psm1') {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
    $calls = $ast.FindAll({ param ($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -match '^\w+-Dba' }, $true)
    foreach ($call in $calls) {
        $name = $call.GetCommandName()
        $where = '{0}:{1} {2}' -f $file.Name, $call.Extent.StartLineNumber, $name
        $command = Get-Command -Name $name -Module dbatools -ErrorAction SilentlyContinue
        if (-not $command) {
            "$where does not exist"
            continue
        }
        $used = @($call.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] } | ForEach-Object -Process { $_.ParameterName })
        foreach ($splat in $call.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.VariableExpressionAst] -and $_.Splatted }) {
            if (-not $splatKeys.ContainsKey($splat.VariablePath.UserPath)) {
                "$where splats @$($splat.VariablePath.UserPath), which this test does not know"
                continue
            }
            $used += $splatKeys[$splat.VariablePath.UserPath]
        }
        $known = @($command.Parameters.Keys) + @($command.Parameters.Values | ForEach-Object -Process { $_.Aliases })
        foreach ($parameter in $used | Where-Object { $_ -notin $known }) {
            "$where has no parameter -$parameter"
        }
    }
}
'@
        $problems = & (Join-Path -Path $PSHOME -ChildPath 'pwsh') -NoProfile -NonInteractive -File $checkScript -TemplatePath $script:templatePath -Version $dbatoolsVersion

        $LASTEXITCODE | Should -Be 0
        $problems | Should -BeNullOrEmpty
    }
}
