BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Write-SqlWizardPackageFile' -Tag 'Unit' {
    BeforeEach {
        $script:root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $script:root -ItemType Directory
    }

    It 'Writes UTF-8 without BOM with CRLF line endings into a new folder' {
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root } -ScriptBlock {
            param ($Root)
            Write-SqlWizardPackageFile -Root $Root -RelativePath 'Nodes/SQL1.psd1' -Content "a`nb`r`nä"
        }

        $result | Should -BeExactly 'Nodes/SQL1.psd1'
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path -Path $script:root -ChildPath 'Nodes\SQL1.psd1'))
        $bytes[0] | Should -Not -Be 0xEF
        [System.Text.Encoding]::UTF8.GetString($bytes) | Should -BeExactly "a`r`nb`r`nä"
    }

    It 'Refuses the path <_>' -ForEach @('../outside.txt', 'a/../../outside.txt', '..', 'a\b.txt', 'C:/x.txt', 'c:x.txt', '/rooted.txt', "a`nb.txt") {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:root; RelativePath = $_ } -ScriptBlock {
            param ($Root, $RelativePath)
            { Write-SqlWizardPackageFile -Root $Root -RelativePath $RelativePath -Content 'x' } | Should -Throw -ExceptionType ([System.ArgumentException])
        }

        @(Get-ChildItem -LiteralPath (Split-Path -Path $script:root -Parent) -Recurse -File -Filter '*.txt').Count | Should -Be 0
    }
}
