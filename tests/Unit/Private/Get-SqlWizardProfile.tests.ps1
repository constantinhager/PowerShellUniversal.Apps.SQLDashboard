BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-get.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Confirm:$false
            $fabrikam = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Environment' -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -LayerId $fabrikam.Id -Name 'Dev' -Confirm:$false
            @{ Prod = $prod.Id }
        }
    }

    It 'Returns the profiles of every layer of the caller''s customer, in layer order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $profiles = @(Get-SqlWizardProfile -Context $Data.ContosoReader)
            $profiles.Name | Should -Be @('Prod', 'Frankfurt')
            $profiles.LayerName | Should -Be @('Environment', 'Site')
            $profiles[0].PSObject.TypeNames | Should -Contain 'SqlWizard.Profile'
        }
    }

    It 'Returns one profile by id, and every customer''s to an Administrator' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $prod = Get-SqlWizardProfile -Context $Data.ContosoAuthor -Id $Ids.Prod
            $prod.Name | Should -Be 'Prod'
            $prod.Settings['maxDop'] | Should -Be 8
            @(Get-SqlWizardProfile -Context $Data.Admin).Count | Should -Be 3
            @(Get-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.FabrikamId).Name | Should -Be @('Dev')
        }
    }

    It 'Returns nothing of another customer, also when asked by id' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            Get-SqlWizardProfile -Context $Data.FabrikamAuthor -Id $Ids.Prod | Should -BeNullOrEmpty
            Get-SqlWizardProfile -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }
}
