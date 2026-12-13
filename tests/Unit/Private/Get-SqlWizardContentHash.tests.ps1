BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    function New-TestPackageFolder {
        param ([string]$Path)
        $null = New-Item -Path (Join-Path -Path $Path -ChildPath 'Nodes') -ItemType Directory -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $Path -ChildPath 'b.txt'), 'b')
        [System.IO.File]::WriteAllText((Join-Path -Path $Path -ChildPath 'Nodes\a.psd1'), '@{}')
        [System.IO.File]::WriteAllText((Join-Path -Path $Path -ChildPath 'B.txt2'), 'B')
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardContentHash' -Tag 'Unit' {
    It 'Lists one ordinally sorted line per file and hashes the LF-joined lines' {
        $path = Join-Path -Path $TestDrive -ChildPath 'one'
        New-TestPackageFolder -Path $path

        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            Get-SqlWizardContentHash -Path $Path
        }

        $sha = { param ($Text) [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Text))) }
        $result.Lines | Should -Be @(
            "B.txt2 $(& $sha 'B')"
            "Nodes/a.psd1 $(& $sha '@{}')"
            "b.txt $(& $sha 'b')"
        )
        $result.ContentHash | Should -BeExactly (& $sha ($result.Lines -join "`n"))
    }

    It 'Ignores manifest.json at the root but not elsewhere, and ignores file times' {
        $path = Join-Path -Path $TestDrive -ChildPath 'two'
        New-TestPackageFolder -Path $path
        $before = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        [System.IO.File]::WriteAllText((Join-Path -Path $path -ChildPath 'manifest.json'), '{}')
        (Get-Item -LiteralPath (Join-Path -Path $path -ChildPath 'b.txt')).LastWriteTimeUtc = [datetime]::new(2000, 1, 1)
        $withManifest = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        [System.IO.File]::WriteAllText((Join-Path -Path $path -ChildPath 'Nodes\manifest.json'), '{}')
        $withNestedManifest = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        $withManifest | Should -BeExactly $before
        $withNestedManifest | Should -Not -Be $before
    }

    It 'Changes when one byte of a file changes' {
        $path = Join-Path -Path $TestDrive -ChildPath 'three'
        New-TestPackageFolder -Path $path
        $before = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        [System.IO.File]::WriteAllText((Join-Path -Path $path -ChildPath 'b.txt'), 'c')
        $after = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }

        $after | Should -Not -Be $before
    }
}
