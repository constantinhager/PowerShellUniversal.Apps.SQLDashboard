BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The LDAP queries need a domain; their callers mock this function, and the LAB check runs it against the lab domain.
Describe 'Search-SqlWizardDirectory' -Tag 'Unit' {
    It 'Offers a search and a RootDSE read, and needs no ActiveDirectory module' {
        $command = InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-Command -Name Search-SqlWizardDirectory }
        $command.ParameterSets.Name | Should -Contain 'Search'
        $command.ParameterSets.Name | Should -Contain 'RootDse'
        $command.Definition | Should -Not -BeLike '*Import-Module*'
        $command.Definition | Should -BeLike '*System.DirectoryServices.DirectorySearcher*'
    }
}
