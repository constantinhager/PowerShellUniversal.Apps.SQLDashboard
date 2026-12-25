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
Describe 'New-SqlWizardOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'team-new.db')
    }

    It 'Adds a team to the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $team = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name ' AD ' -Confirm:$false
            $team.PSObject.TypeNames | Should -Contain 'SqlWizard.OwnerTeam'
            $team.Name | Should -Be 'AD'
            $team.CustomerId | Should -Be $Data.ContosoId
            $team.CreatedBy | Should -Be 'admin'
            $team.ProfileModes | Should -BeNullOrEmpty
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'AD' -Confirm:$false).Name | Should -Be 'AD' -Because 'each customer has its own teams'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a duplicate in any letter case'; Name = 'ad'; Exception = [System.InvalidOperationException] }
        @{ Case = 'the team SQL'; Name = 'SQL'; Exception = [System.ArgumentException] }
        @{ Case = 'a name with a hyphen'; Name = 'AD-Team'; Exception = [System.ArgumentException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Name = $Name; Exception = $Exception } -ScriptBlock {
            param ($Data, $Name, $Exception)
            { New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name $Name -Confirm:$false } | Should -Throw -ExceptionType $Exception
        }
    }

    It 'Refuses an Author, and a customer the caller cannot see' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardOwnerTeam -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { New-SqlWizardOwnerTeam -Context $Data.FabrikamAuthor -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
