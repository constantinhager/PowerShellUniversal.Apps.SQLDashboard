BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardCanonicalJson' -Tag 'Unit' {
    It 'Gives two dictionaries with the same keys the same text, whatever their order' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $first = ConvertTo-SqlWizardCanonicalJson -Value @{ type = 'Gmsa'; name = 'LAB\sql$'; extra = @{ b = 1; a = 2 } }
            $second = ConvertTo-SqlWizardCanonicalJson -Value ([ordered]@{ extra = [ordered]@{ a = 2; b = 1 }; name = 'LAB\sql$'; type = 'Gmsa' })
            $first | Should -BeExactly $second
            $first | Should -BeExactly '{"extra":{"a":2,"b":1},"name":"LAB\\sql$","type":"Gmsa"}'
        }
    }

    It 'Writes <Case> as <Expected>' -ForEach @(
        @{ Case = 'nothing'; Value = $null; Expected = '' }
        @{ Case = 'a number'; Value = 1433; Expected = '1433' }
        @{ Case = 'a Boolean'; Value = $true; Expected = 'true' }
        @{ Case = 'a list of one'; Value = @('WhoIsActive'); Expected = '["WhoIsActive"]' }
        @{ Case = 'an empty list'; Value = @(); Expected = '[]' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Value = $Value; Expected = $Expected } -ScriptBlock {
            param ($Value, $Expected)
            ConvertTo-SqlWizardCanonicalJson -Value $Value | Should -BeExactly $Expected
        }
    }
}
