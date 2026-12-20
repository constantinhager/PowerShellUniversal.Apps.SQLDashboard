BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layer-get.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false
            $erp = New-SqlWizardProfile -Context $Data.Admin -LayerId $application.Id -Name 'ERP' -Confirm:$false
            $fabrikamLayer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Site' -Confirm:$false
            $null = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'ERP-PROD' -Owner 'DBA team' -ProfileId $prod.Id, $erp.Id -Confirm:$false
            @{ Environment = $environment.Id; Application = $application.Id; Prod = $prod.Id; Fabrikam = $fabrikamLayer.Id }
        }
    }

    It 'Returns the customer''s layers in merge order with their profiles, to <User>' -ForEach @(
        @{ User = 'ContosoAuthor' }
        @{ User = 'ContosoReader' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; User = $User } -ScriptBlock {
            param ($Data, $User)
            $layers = @(Get-SqlWizardProfileLayer -Context $Data.$User)
            $layers.Name | Should -Be @('Environment', 'Application')
            $layers.Position | Should -Be @(1, 2)
            $layers[0].PSObject.TypeNames | Should -Contain 'SqlWizard.ProfileLayer'
            $layers[0].Profiles.Name | Should -Be @('Dev', 'Prod')
            ($layers[0].Profiles | Where-Object -Property Name -EQ 'Prod').Settings['maxDop'] | Should -Be 8
            $layers[0].Profiles[0].LayerName | Should -Be 'Environment'
            $layers[0].Profiles[0].CustomerName | Should -Be 'Contoso'
        }
    }

    It 'Counts the definitions that chose a profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layers = @(Get-SqlWizardProfileLayer -Context $Data.ContosoAuthor)
            ($layers[0].Profiles | Where-Object -Property Name -EQ 'Prod').DefinitionCount | Should -Be 1
            ($layers[0].Profiles | Where-Object -Property Name -EQ 'Dev').DefinitionCount | Should -Be 0
            $layers[1].Profiles[0].DefinitionCount | Should -Be 1
        }
    }

    It 'Filters by customer, layer, and profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            @(Get-SqlWizardProfileLayer -Context $Data.Admin).Count | Should -Be 3
            @(Get-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId).Name | Should -Be @('Site')
            @(Get-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.Application).Name | Should -Be @('Application')
            @(Get-SqlWizardProfileLayer -Context $Data.Admin -ProfileId $Ids.Prod).Name | Should -Be @('Environment')
        }
    }

    It 'Returns nothing of another customer, also when asked by id' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            Get-SqlWizardProfileLayer -Context $Data.FabrikamAuthor -Id $Ids.Environment | Should -BeNullOrEmpty
            Get-SqlWizardProfileLayer -Context $Data.FabrikamAuthor -ProfileId $Ids.Prod | Should -BeNullOrEmpty
            Get-SqlWizardProfileLayer -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }
}
