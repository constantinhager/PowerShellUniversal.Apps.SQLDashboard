BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Remove-SqlWizardProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layer-remove.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $empty = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Typo' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            @{ Environment = $environment.Id; Empty = $empty.Id; Site = $site.Id }
        }
    }

    It 'Refuses a layer with profiles, an Author, and a layer the caller cannot see' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Remove-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Environment -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException])
            { Remove-SqlWizardProfileLayer -Context $Data.ContosoAuthor -Id $Ids.Empty -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Remove-SqlWizardProfileLayer -Context $Data.FabrikamAuthor -Id $Ids.Empty -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId).Count | Should -Be 3
        }
    }

    It 'Removes an empty layer and closes the gap in the merge order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            Remove-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Empty -Confirm:$false
            $layers = @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId)
            $layers.Name | Should -Be @('Environment', 'Site')
            $layers.Position | Should -Be @(1, 2)
        }
    }
}
