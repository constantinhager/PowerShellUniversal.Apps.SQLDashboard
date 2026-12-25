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
Describe 'Rename-SqlWizardOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'team-rename.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $team = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff'; Network = 'Verify' } -Confirm:$false
            @{ Team = $team.Id; Prod = $prod.Id }
        }
    }

    It 'Renames the team and moves the modes the profiles set for it' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            (Rename-SqlWizardOwnerTeam -Context $Data.Admin -Id $Ids.Team -Name 'Directory' -Confirm:$false).Name | Should -Be 'Directory'
            $modes = (Get-SqlWizardProfile -Context $Data.Admin -Id $Ids.Prod).ExecutionModes
            $modes['Directory'] | Should -Be 'Handoff'
            $modes.ContainsKey('AD') | Should -BeFalse
            $modes['Network'] | Should -Be 'Verify'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'the name of another team'; Name = 'network'; Exception = [System.InvalidOperationException] }
        @{ Case = 'the team SQL'; Name = 'SQL'; Exception = [System.ArgumentException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; Name = $Name; Exception = $Exception } -ScriptBlock {
            param ($Data, $Ids, $Name, $Exception)
            { Rename-SqlWizardOwnerTeam -Context $Data.Admin -Id $Ids.Team -Name $Name -Confirm:$false } | Should -Throw -ExceptionType $Exception
        }
    }

    It 'Refuses an Author, and a member of another customer like an unknown team' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Rename-SqlWizardOwnerTeam -Context $Data.ContosoAuthor -Id $Ids.Team -Name 'Other' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Rename-SqlWizardOwnerTeam -Context $Data.FabrikamAuthor -Id $Ids.Team -Name 'Other' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
