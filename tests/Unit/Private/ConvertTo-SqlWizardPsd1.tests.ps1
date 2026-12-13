BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardPsd1' -Tag 'Unit' {
    It 'Round-trips the hostile string <Name> as data' -ForEach @(
        @{ Name = 'quotes of every kind'; Value = "a'b‘c’d‚e‛f""g" }
        @{ Name = 'a subexpression'; Value = '$(Remove-Item -Path C:\ -Recurse)' }
        @{ Name = 'a variable and backticks'; Value = '$env:COMPUTERNAME `n `$x' }
        @{ Name = 'a closing quote followed by code'; Value = "'; Remove-Item C:\; '" }
        @{ Name = 'a smart closing quote followed by code'; Value = "’; Remove-Item C:\; ’" }
        @{ Name = 'a very long string'; Value = 'x' * 100000 }
        @{ Name = 'an empty string'; Value = '' }
    ) {
        $path = Join-Path -Path $TestDrive -ChildPath 'roundtrip.psd1'
        # The key holds a smart quote, which ends a single-quoted string in PowerShell.
        $oddKey = "Odd key ’"
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Value = $Value; Path = $path; OddKey = $oddKey } -ScriptBlock {
            param ($Value, $Path, $OddKey)
            [System.IO.File]::WriteAllText($Path, (ConvertTo-SqlWizardPsd1 -InputObject @{ Text = $Value; $OddKey = $Value }))
        }

        $data = Import-PowerShellDataFile -LiteralPath $path
        $data.Text | Should -BeExactly $Value
        $data[$oddKey] | Should -BeExactly $Value
    }

    It 'Writes keys in ordinal order with four-space indentation and CRLF' {
        $text = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardPsd1 -InputObject @{ b = 1; B2 = 2; a = @('x', 2); c = @{} }
        }

        $text | Should -BeExactly "@{`r`n    B2 = 2`r`n    a = @(`r`n        'x'`r`n        2`r`n    )`r`n    b = 1`r`n    c = @{}`r`n}`r`n"
    }

    It 'Round-trips numbers, Boolean values, $null, nested data, and dates in UTC' {
        $path = Join-Path -Path $TestDrive -ChildPath 'types.psd1'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $path } -ScriptBlock {
            param ($Path)
            $data = [pscustomobject]@{
                Big     = [long]::MaxValue
                Small   = -5
                Yes     = $true
                No      = $false
                Nothing = $null
                Date    = [datetime]::new(2026, 1, 2, 3, 4, 5, [System.DateTimeKind]::Utc)
                Nested  = @{ List = @(@{ Letter = 'S'; SizeGB = 40 }, $null) }
            }
            [System.IO.File]::WriteAllText($Path, (ConvertTo-SqlWizardPsd1 -InputObject $data))
        }

        $data = Import-PowerShellDataFile -LiteralPath $path
        $data.Big | Should -Be ([long]::MaxValue)
        $data.Small | Should -Be -5
        $data.Yes | Should -BeTrue
        $data.No | Should -BeFalse
        $data.ContainsKey('Nothing') | Should -BeTrue
        $data.Nothing | Should -BeNullOrEmpty
        $data.Date | Should -BeExactly '2026-01-02T03:04:05.0000000Z'
        $data.Nested.List[0].SizeGB | Should -Be 40
        $data.Nested.List.Count | Should -Be 2
    }

    It 'Writes the same text under the culture <_>' -ForEach @('de-DE', 'ar-SA', 'tr-TR') {
        $expected = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            ConvertTo-SqlWizardPsd1 -InputObject @{ Number = -1234567; Date = [datetime]::new(2026, 12, 31, 23, 0, 0, [System.DateTimeKind]::Utc); Name = 'Iı' }
        }

        $original = [System.Globalization.CultureInfo]::CurrentCulture
        try {
            [System.Globalization.CultureInfo]::CurrentCulture = [System.Globalization.CultureInfo]::new($_)
            $text = InModuleScope -ModuleName $script:moduleName -ScriptBlock {
                ConvertTo-SqlWizardPsd1 -InputObject @{ Number = -1234567; Date = [datetime]::new(2026, 12, 31, 23, 0, 0, [System.DateTimeKind]::Utc); Name = 'Iı' }
            }
        }
        finally {
            [System.Globalization.CultureInfo]::CurrentCulture = $original
        }

        $text | Should -BeExactly $expected
    }

    It 'Refuses the control character <Name>' -ForEach @(
        @{ Name = 'line feed'; Value = "a`nb" }
        @{ Name = 'carriage return'; Value = "a`rb" }
        @{ Name = 'null'; Value = "a$([char]0)b" }
        @{ Name = 'escape'; Value = "a$([char]27)b" }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Value = $Value } -ScriptBlock {
            param ($Value)
            { ConvertTo-SqlWizardPsd1 -InputObject @{ Text = $Value } } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Refuses a control character in a key' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            { ConvertTo-SqlWizardPsd1 -InputObject @{ "a`nb" = 1 } } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Refuses the unsupported type <Name>' -ForEach @(
        @{ Name = 'double'; Value = 1.5 }
        @{ Name = 'decimal'; Value = [decimal]1 }
        @{ Name = 'script block'; Value = { 'code' } }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Value = $Value } -ScriptBlock {
            param ($Value)
            { ConvertTo-SqlWizardPsd1 -InputObject @{ Value = $Value } } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Refuses keys that differ only in case instead of dropping one' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $data = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
            $data['name'] = 1
            $data['Name'] = 2
            { ConvertTo-SqlWizardPsd1 -InputObject $data } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }

    It 'Refuses data nested deeper than 32 levels' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $data = @{}
            for ($level = 0; $level -lt 40; $level++) {
                $data = @{ Inner = $data }
            }
            { ConvertTo-SqlWizardPsd1 -InputObject $data } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }
}
