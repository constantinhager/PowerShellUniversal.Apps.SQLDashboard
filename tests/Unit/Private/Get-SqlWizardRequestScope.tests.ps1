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
Describe 'Get-SqlWizardRequestScope' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'scope.db')
    }

    It 'Gives <Name> AllTeams <AllTeams>, Admin <Admin>, and <Teams> team(s) for Contoso' -ForEach @(
        @{ Name = 'an Administrator'; Caller = 'Admin'; AllTeams = $true; Admin = $true; Teams = 0 }
        @{ Name = 'the Contoso Admin'; Caller = 'ContosoAdmin'; AllTeams = $true; Admin = $true; Teams = 0 }
        @{ Name = 'a Contoso reader'; Caller = 'ContosoReader'; AllTeams = $true; Admin = $false; Teams = 0 }
        @{ Name = 'an AD team member'; Caller = 'AdMember'; AllTeams = $false; Admin = $false; Teams = 1 }
    ) {
        $scope = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Caller = $Caller } -ScriptBlock {
            param ($Data, $Caller)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Get-SqlWizardRequestScope -Context $Data.$Caller -Connection $connection
            }
            finally {
                $connection.Dispose()
            }
        }
        $contoso = $scope[$script:data.ContosoId]
        $contoso.AllTeams | Should -Be $AllTeams
        $contoso.Admin | Should -Be $Admin
        @($contoso.TeamIds).Count | Should -Be $Teams
    }

    It 'Gives a Fabrikam author nothing of Contoso' {
        $scope = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Get-SqlWizardRequestScope -Context $Data.FabrikamAuthor -Connection $connection
            }
            finally {
                $connection.Dispose()
            }
        }
        $scope.ContainsKey($script:data.ContosoId) | Should -BeFalse
        $scope.ContainsKey($script:data.FabrikamId) | Should -BeTrue
    }
}
