BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Set-SqlWizardProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layer-set.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @{
                Environment = (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false).Id
                Application = (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false).Id
                Site        = (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false).Id
            }
        }
    }

    It 'Renames a layer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            (Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Application -Name 'Workload' -Confirm:$false).Name | Should -Be 'Workload'
        }
    }

    It 'Moves a layer up and down and keeps the positions without gaps' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Site -Move Up -Confirm:$false
            @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId).Name | Should -Be @('Environment', 'Site', 'Workload')
            $null = Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Environment -Move Down -Confirm:$false
            $layers = @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId)
            $layers.Name | Should -Be @('Site', 'Environment', 'Workload')
            $layers.Position | Should -Be @(1, 2, 3)
        }
    }

    It 'Leaves the first layer first when it moves up' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            (Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Site -Move Up -Confirm:$false).Position | Should -Be 1
        }
    }

    It 'Refuses the name of another layer, an Author, and an unknown layer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Site -Name 'ENVIRONMENT' -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException])
            { Set-SqlWizardProfileLayer -Context $Data.ContosoAuthor -Id $Ids.Site -Move Down -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Set-SqlWizardProfileLayer -Context $Data.FabrikamAuthor -Id $Ids.Site -Move Down -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { Set-SqlWizardProfileLayer -Context $Data.Admin -Id ([guid]::NewGuid().ToString()) -Name 'X' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
