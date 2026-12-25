BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}


Describe 'Get-SqlWizardDefinitionLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layers.db')
        $script:ids = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $fabrikamLayer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Environment' -Confirm:$false
            @{
                ApplicationId = $application.Id
                Erp           = (New-SqlWizardProfile -Context $Data.Admin -LayerId $application.Id -Name 'ERP' -Settings @{ maxDop = 4 } -Confirm:$false).Id
                Prod          = (New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false).Id
                Dev           = (New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false).Id
                Fabrikam      = (New-SqlWizardProfile -Context $Data.Admin -LayerId $fabrikamLayer.Id -Name 'Prod' -Confirm:$false).Id
            }
        }
    }

    It 'Returns the baseline and no profiles when none is chosen' {
        $layers = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId
        }

        $layers.PSObject.TypeNames | Should -Contain 'SqlWizard.DefinitionLayer'
        $layers.Baseline | Should -BeOfType [System.Collections.IDictionary]
        $layers.Profiles | Should -BeNullOrEmpty
        $layers.Ignored | Should -BeNullOrEmpty
    }

    It 'Returns the chosen profiles in layer order with their origin labels' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $layers = Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -ProfileId $Ids.Erp, $Ids.Prod
            $layers.Profiles.Origin | Should -Be @('Environment Prod', 'Application ERP')
            $layers.Profiles[1].Settings['maxDop'] | Should -Be 4

            # Moving a layer changes which profile wins.
            $null = Set-SqlWizardProfileLayer -Context $Data.Admin -Id $Ids.ApplicationId -Move Up -Confirm:$false
            (Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -ProfileId $Ids.Erp, $Ids.Prod).Profiles.Origin | Should -Be @('Application ERP', 'Environment Prod')
        }
    }

    It 'Ignores a second profile of a layer, an unknown one, and one of another customer' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $layers = Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -ProfileId $Ids.Dev, $Ids.Prod, 'removed', $Ids.Fabrikam, ''
            $layers.Profiles.ProfileName | Should -Be @('Dev')
            $layers.Ignored | Should -Be @($Ids.Prod, 'removed', $Ids.Fabrikam)
        }
    }

    It 'Returns the policies of the baseline and of each chosen profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Rules' -Confirm:$false
            $ruled = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Ruled' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $ruled.Id -Policy @(@{ setting = 'tlsThumbprint'; type = 'Required' }) -Confirm:$false

            $layers = Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -ProfileId $ruled.Id

            $layers.BaselinePolicies.Count | Should -Be 0
            $layers.Profiles[0].Policies[0]['setting'] | Should -Be 'tlsThumbprint'
        }
    }
}