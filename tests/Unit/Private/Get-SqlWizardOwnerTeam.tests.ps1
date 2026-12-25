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
Describe 'Get-SqlWizardOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'team-get.db')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Cloud' -Confirm:$false
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
            $dev = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Dev' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $dev.Id -ExecutionMode @{ AD = 'Execute'; Network = 'Verify' } -Confirm:$false
        }
    }

    It 'Returns the customer''s teams by name with the profiles that set a mode' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $teams = @(Get-SqlWizardOwnerTeam -Context $Data.ContosoReader -CustomerId $Data.ContosoId)
            $teams.Name | Should -Be @('AD', 'Network')
            $ad = $teams | Where-Object -Property Name -EQ 'AD'
            @($ad.ProfileModes | ForEach-Object -Process { "$($_.Origin): $($_.Mode)" }) | Should -Be @('Environment Dev: Execute', 'Environment Prod: Handoff')
            @(($teams | Where-Object -Property Name -EQ 'Network').ProfileModes).Count | Should -Be 1
        }
    }

    It 'Shows nobody another customer''s teams' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @(Get-SqlWizardOwnerTeam -Context $Data.FabrikamAuthor).Name | Should -Be @('Cloud')
            Get-SqlWizardOwnerTeam -Context $Data.FabrikamAuthor -CustomerId $Data.ContosoId | Should -BeNullOrEmpty
            Get-SqlWizardOwnerTeam -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }
}
