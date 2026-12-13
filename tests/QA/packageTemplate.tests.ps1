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

    It 'Should require the PSFramework version the package pins' {
        $packagePins = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:templatePath -ChildPath '..\Data\PackageDependencies.psd1')
        $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:templatePath -ChildPath 'Modules\SqlInstall\SqlInstall.psd1')

        $requirement = $manifest.RequiredModules | Where-Object -FilterScript { $_.ModuleName -eq 'PSFramework' }
        $requirement.RequiredVersion | Should -Be $packagePins.PSFramework
    }
}
