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
Describe 'Set-SqlWizardOwnerTeamGroup' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "teamgroup-$([guid]::NewGuid()).db")
        $script:teamId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false).Id
        }
    }

    It 'Adds, changes, and removes the role record of the team' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamId = $script:teamId } -ScriptBlock {
            param ($Data, $TeamId)
            Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup ' LAB\AD-Team ' -Confirm:$false | Should -BeNullOrEmpty
            $role = Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Permission -EQ 'OwnerTeam'
            $role.RoleName | Should -BeExactly 'Contoso-OwnerTeam-AD'
            $role.IdentityGroup | Should -BeExactly 'LAB\AD-Team'

            (Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup 'LAB\AD-Admins' -Confirm:$false).IdentityGroup | Should -BeExactly 'LAB\AD-Team'
            (Get-SqlWizardOwnerTeam -Context $Data.Admin -Id $TeamId).IdentityGroup | Should -BeExactly 'LAB\AD-Admins'

            (Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup '' -Confirm:$false).IdentityGroup | Should -BeExactly 'LAB\AD-Admins'
            @(Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Permission -EQ 'OwnerTeam').Count | Should -Be 0
        }
    }

    It 'Refuses an Author of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamId = $script:teamId } -ScriptBlock {
            param ($Data, $TeamId)
            { Set-SqlWizardOwnerTeamGroup -Context $Data.ContosoAuthor -Id $TeamId -IdentityGroup 'LAB\AD-Team' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Gives a member of the team''s role the team and nothing of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamId = $script:teamId } -ScriptBlock {
            param ($Data, $TeamId)
            $null = Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup 'LAB\AD-Team' -Confirm:$false
            $member = New-SqlWizardDataContext -UserName 'adteam1' -Role 'SqlWizard-User', 'Contoso-OwnerTeam-AD' -DatabasePath $Data.DatabasePath
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                (Get-SqlWizardCustomerAccess -Context $member -Connection $connection).Count | Should -Be 0
                $teams = Get-SqlWizardCustomerAccess -Context $member -Connection $connection -OwnerTeam
                $teams.Keys | Should -Be @($Data.ContosoId)
                $teams[$Data.ContosoId] | Should -Be @($TeamId)
                (Get-SqlWizardCustomerAccess -Context $Data.Admin -Connection $connection -OwnerTeam).Count | Should -Be 0
                (Get-SqlWizardCustomerAccess -Context $Data.ContosoAuthor -Connection $connection -OwnerTeam).Count | Should -Be 0
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Renames the role record with the team' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamId = $script:teamId } -ScriptBlock {
            param ($Data, $TeamId)
            $null = Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup 'LAB\AD-Team' -Confirm:$false
            $renamed = Rename-SqlWizardOwnerTeam -Context $Data.Admin -Id $TeamId -Name 'Directory' -Confirm:$false
            $renamed.RoleName | Should -BeExactly 'Contoso-OwnerTeam-Directory'
            $renamed.IdentityGroup | Should -BeExactly 'LAB\AD-Team'
        }
    }

    It 'Counts open requests, refuses to remove a team with one, and keeps done requests with the team''s name' {
        $openId = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $script:teamId -Status 'Sent'
        $doneId = New-SqlWizardTestRequest -Context $script:data.Admin -CustomerId $script:data.ContosoId -OwnerTeamId $script:teamId -Status 'Attested'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamId = $script:teamId; OpenId = $openId; DoneId = $doneId } -ScriptBlock {
            param ($Data, $TeamId, $OpenId, $DoneId)
            $null = Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $TeamId -IdentityGroup 'LAB\AD-Team' -Confirm:$false
            (Get-SqlWizardOwnerTeam -Context $Data.ContosoReader -Id $TeamId).OpenRequests | Should -Be 1
            { Remove-SqlWizardOwnerTeam -Context $Data.Admin -Id $TeamId -Confirm:$false } | Should -Throw -ExpectedMessage '*has 1 open request(s)*'

            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $OpenId } -CommandText "UPDATE PrerequisiteRequest SET Status = 'Cancelled' WHERE Id = `$Id;"
            }
            finally {
                $connection.Dispose()
            }
            Remove-SqlWizardOwnerTeam -Context $Data.Admin -Id $TeamId -Confirm:$false
            @(Get-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Permission -EQ 'OwnerTeam').Count | Should -Be 0

            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                $kept = Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Id = $DoneId } -CommandText 'SELECT OwnerTeamId, TeamName, Status FROM PrerequisiteRequest WHERE Id = $Id;'
            }
            finally {
                $connection.Dispose()
            }
            $kept.OwnerTeamId | Should -BeNullOrEmpty
            $kept.TeamName | Should -BeExactly 'AD'
            $kept.Status | Should -BeExactly 'Attested'
        }
    }
}
