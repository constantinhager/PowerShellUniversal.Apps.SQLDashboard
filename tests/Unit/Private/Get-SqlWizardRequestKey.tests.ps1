BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardRequestKey' -Tag 'Unit' {
    It 'Gives the same key for another team spelling and differs for other details' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $one = Get-SqlWizardRequestKey -Request ([pscustomobject]@{ Team = 'AD'; Step = 'Spn'; Title = 'Register the SPNs'; Details = @('MSSQLSvc/a:1433') })
            $two = Get-SqlWizardRequestKey -Request ([pscustomobject]@{ Team = 'ad'; Step = 'Spn'; Title = 'Register the SPNs'; Details = @('MSSQLSvc/a:1433') })
            $three = Get-SqlWizardRequestKey -Request ([pscustomobject]@{ Team = 'AD'; Step = 'Spn'; Title = 'Register the SPNs'; Details = @('MSSQLSvc/a:14336') })

            $one.Key | Should -Match '^[0-9a-f]{64}$'
            $two.Key | Should -BeExactly $one.Key
            $three.Key | Should -Not -Be $one.Key
            $one.Objects | Should -BeExactly '{"details":["MSSQLSvc/a:1433"],"title":"Register the SPNs"}'
        }
    }
}
