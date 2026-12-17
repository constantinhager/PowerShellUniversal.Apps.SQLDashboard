BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardToolArchive' -Tag 'Unit' {
    BeforeAll {
        $script:folder = Join-Path -Path $TestDrive -ChildPath 'tools'
        $null = New-Item -Path $script:folder -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $script:folder -ChildPath 'WhoIsActive.zip') -Value 'archive' -NoNewline
    }

    It 'Lists every tool, present or not, with size, date, and hash' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = $script:folder } -ScriptBlock {
            param ($Folder)
            $archives = @(Get-SqlWizardToolArchive -Path $Folder)

            $archives.Count | Should -Be 3
            $present = $archives | Where-Object -Property Name -EQ 'WhoIsActive'
            $present.Present | Should -BeTrue
            $present.SizeKB | Should -Be 1
            $present.Sha256 | Should -Be (Get-FileHash -LiteralPath (Join-Path -Path $Folder -ChildPath 'WhoIsActive.zip')).Hash
            $present.Updated | Should -BeOfType ([datetime])

            $missing = $archives | Where-Object -Property Name -EQ 'MaintenanceSolution'
            $missing.Present | Should -BeFalse
            $missing.Sha256 | Should -BeNullOrEmpty
            $missing.FilePath | Should -Be (Join-Path -Path $Folder -ChildPath 'MaintenanceSolution.zip')
        }
    }

    It 'Returns one tool by name, also when the folder does not exist' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Folder = (Join-Path -Path $TestDrive -ChildPath 'none') } -ScriptBlock {
            param ($Folder)
            $archive = Get-SqlWizardToolArchive -Name 'FirstResponderKit' -Path $Folder

            $archive.Name | Should -Be 'FirstResponderKit'
            $archive.Present | Should -BeFalse
        }
    }
}
