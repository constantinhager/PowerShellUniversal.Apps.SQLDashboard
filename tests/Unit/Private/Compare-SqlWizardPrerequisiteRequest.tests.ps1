BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Compare-SqlWizardPrerequisiteRequest' -Tag 'Unit' {
    BeforeAll {
        $script:draft = @(
            [pscustomobject]@{ Team = 'AD'; Step = 'GmsaAccount'; Mode = 'Handoff'; Origin = 'Environment: Prod'; Title = 'Create the gMSA sqlwp15$'; Details = @('OU: OU=SQL') }
            [pscustomobject]@{ Team = 'AD'; Step = 'Spn'; Mode = 'Handoff'; Origin = 'Environment: Prod'; Title = 'Register the SPNs on sqlwp15$'; Details = @('MSSQLSvc/n1:14336') }
            [pscustomobject]@{ Team = 'AD'; Step = 'Firewall'; Mode = 'Handoff'; Origin = ''; Title = 'Open the port'; Details = @() }
            [pscustomobject]@{ Team = 'Network'; Step = 'Dns'; Mode = 'Verify'; Origin = ''; Title = 'No request: the run checks DNS.'; Details = @() }
        )
        $at = [datetime]::new(2026, 12, 27, 10, 40, 0, [System.DateTimeKind]::Utc)
        $newStored = {
            param ($Id, $Step, $Title, $Details, $Status, $Events)
            [pscustomobject]@{ Id = $Id; TeamName = 'AD'; StepName = $Step; Title = $Title; Details = [string[]]$Details; Status = $Status; Open = $Status -cin 'Created', 'Sent', 'Checking', 'CheckFailed'; Version = 2; Events = @($Events) }
        }
        $script:stored = @(
            & $newStored 'gmsa' 'GmsaAccount' 'Create the gMSA sqlwp15$' @('OU: OU=SQL') 'Attested' @([pscustomobject]@{ At = $at; Source = 'adteam1'; Status = 'Attested'; Message = 'Marked done' })
            & $newStored 'spn' 'Spn' 'Register the SPNs on sqlwp15$' @('MSSQLSvc/n1:14335') 'Sent' @()
            & $newStored 'old' 'Cleanup' 'Remove the old SPN' @() 'Sent' @()
            & $newStored 'done' 'Cleanup' 'Old done' @() 'Attested' @()
            & $newStored 'gone' 'Spn' 'Cancelled one' @() 'Cancelled' @()
        )
    }

    It 'Marks each request Unchanged, Replaced, New, Verify, or Dropped' {
        $rows = InModuleScope -ModuleName $script:moduleName -Parameters @{ Draft = $script:draft; Stored = $script:stored } -ScriptBlock {
            param ($Draft, $Stored)
            Compare-SqlWizardPrerequisiteRequest -Request $Draft -Stored $Stored
        }

        @($rows | ForEach-Object -Process { "$($_.Step):$($_.Change)" }) | Should -Be @('GmsaAccount:Unchanged', 'Spn:Replaced', 'Firewall:New', 'Dns:Verify', 'Cleanup:Dropped')
        $rows[0].Status | Should -BeExactly 'Attested'
        $rows[0].StatusBy | Should -BeExactly 'adteam1'
        $rows[0].Version | Should -Be 2
        $rows[1].Previous.Id | Should -BeExactly 'spn'
        $rows[1].Status | Should -BeExactly 'Sent'
        $rows[2].Status | Should -BeNullOrEmpty
        $rows[4].Title | Should -BeExactly 'Remove the old SPN'
    }

    It 'Returns only the draft as New without stored requests' {
        $rows = InModuleScope -ModuleName $script:moduleName -Parameters @{ Draft = $script:draft } -ScriptBlock {
            param ($Draft)
            Compare-SqlWizardPrerequisiteRequest -Request $Draft -Stored @()
        }
        @($rows.Change) | Should -Be @('New', 'New', 'New', 'Verify')
    }
}
