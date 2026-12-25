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
Describe 'Remove-SqlWizardOwnerTeam' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'team-remove.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $ad = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
            $network = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false
            @{ AD = $ad.Id; Network = $network.Id; Prod = $prod.Id }
        }
    }

    It 'Refuses a team a profile sets a mode for, with the profile names' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Remove-SqlWizardOwnerTeam -Context $Data.Admin -Id $Ids.AD -Confirm:$false } | Should -Throw -ExpectedMessage 'The team AD has an execution mode in the profiles Environment Prod. Set it to Not set there first.'
        }
    }

    It 'Refuses an Author, then removes a team no profile sets' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Remove-SqlWizardOwnerTeam -Context $Data.ContosoAuthor -Id $Ids.Network -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            Remove-SqlWizardOwnerTeam -Context $Data.Admin -Id $Ids.Network -Confirm:$false
            @(Get-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId).Name | Should -Be @('AD')
            { Remove-SqlWizardOwnerTeam -Context $Data.Admin -Id $Ids.Network -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
