BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The flags and the history are tested in Private\Get-SqlWizardNodeInventory.tests.ps1.
Describe 'Get-SqlWizardAppNodeInventory' -Tag 'Unit' -Skip:(-not $IsWindows) {
    It 'Reads the inventories as the signed-in user and passes the filters on' {
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardNodeInventory -MockWith { [pscustomobject]@{ UserName = $Context.UserName; CustomerId = $CustomerId; ComputerName = $ComputerName; History = [bool]$History } }
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $result = Get-SqlWizardAppNodeInventory -CustomerId 'C1' -ComputerName 'SQL1' -History

        $result.UserName | Should -BeExactly 'bob'
        $result.CustomerId | Should -BeExactly 'C1'
        $result.ComputerName | Should -BeExactly 'SQL1'
        $result.History | Should -BeTrue
    }
}
