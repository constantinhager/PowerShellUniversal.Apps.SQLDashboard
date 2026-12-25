BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardRequestCustomer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'requestcustomer.db')
    }

    It 'Lists Contoso for <Name> with <Open> open request(s) and the teams <Teams>' -ForEach @(
        @{ Name = 'an AD team member'; Caller = 'AdMember'; Open = 2; Teams = @('AD'); AllTeams = $false }
        @{ Name = 'a Network team member'; Caller = 'NetworkMember'; Open = 1; Teams = @('Network'); AllTeams = $false }
        @{ Name = 'a Contoso reader'; Caller = 'ContosoReader'; Open = 3; Teams = @(); AllTeams = $true }
    ) {
        $customers = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Caller = $Caller } -ScriptBlock {
            param ($Data, $Caller)
            @(Get-SqlWizardRequestCustomer -Context $Data.$Caller)
        }
        $customers.Count | Should -Be 1
        $customers[0].Name | Should -BeExactly 'Contoso'
        $customers[0].OpenRequests | Should -Be $Open
        @($customers[0].TeamNames) | Should -Be $Teams
        $customers[0].AllTeams | Should -Be $AllTeams
    }

    It 'Lists both customers for an Administrator and none for a user without a role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @(Get-SqlWizardRequestCustomer -Context $Data.Admin).Name | Should -Be @('Contoso', 'Fabrikam')
            Get-SqlWizardRequestCustomer -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }
}
