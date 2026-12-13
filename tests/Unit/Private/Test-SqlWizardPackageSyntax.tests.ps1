BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardPackageSyntax' -Tag 'Unit' {
    BeforeEach {
        $script:root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path (Join-Path -Path $script:root -ChildPath 'Steps') -ItemType Directory
    }

    It 'Returns nothing for valid files' {
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'Steps\Install.ps1'), 'param ($Node) $Node.ComputerName')
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'Definition.psd1'), "@{ Name = 'x' }")
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'manifest.json'), '{ "files": [] }')
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath 'README.md'), '# not parsed {')

        $findings = InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
            param ($Root)
            Test-SqlWizardPackageSyntax -Path $Root
        }

        $findings | Should -BeNullOrEmpty
    }

    It 'Reports <Name>' -ForEach @(
        @{ Name = 'a script that does not parse'; File = 'Steps\Broken.ps1'; Text = 'function x {'; Expected = 'Steps/Broken.ps1' }
        @{ Name = 'a module that does not parse'; File = 'Steps\Broken.psm1'; Text = 'if ('; Expected = 'Steps/Broken.psm1' }
        @{ Name = 'a data file that runs code'; File = 'Node.psd1'; Text = '@{ Name = (Get-Date) }'; Expected = 'Node.psd1' }
        @{ Name = 'a data file that does not parse'; File = 'Node.psd1'; Text = "@{ Name = 'x }"; Expected = 'Node.psd1' }
        @{ Name = 'invalid JSON'; File = 'manifest.json'; Text = '{ "files": [ }'; Expected = 'manifest.json' }
    ) {
        [System.IO.File]::WriteAllText((Join-Path -Path $script:root -ChildPath $File), $Text)

        $findings = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
                param ($Root)
                Test-SqlWizardPackageSyntax -Path $Root
            })

        $findings.Count | Should -BeGreaterThan 0
        $findings.File | Should -Contain $Expected
    }
}
