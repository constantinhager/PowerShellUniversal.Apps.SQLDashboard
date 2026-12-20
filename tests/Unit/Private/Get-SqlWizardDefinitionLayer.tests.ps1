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
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Layers'
    }

    It 'Returns the baseline and no profiles for a definition that chose none' {
        $layers = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $script:data.ContosoAuthor; DefinitionId = $script:version.DefinitionId } -ScriptBlock {
            param ($Context, $DefinitionId)
            Get-SqlWizardDefinitionLayer -Context $Context -DefinitionId $DefinitionId
        }

        $layers.PSObject.TypeNames | Should -Contain 'SqlWizard.DefinitionLayer'
        $layers.Profiles | Should -BeNullOrEmpty
    }

    It 'Returns the chosen profiles in layer order with their origin labels' {
        InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $erp = New-SqlWizardProfile -Context $Data.Admin -LayerId $application.Id -Name 'ERP' -Settings @{ maxDop = 4 } -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'ERP-PROD' -Owner 'DBA team' -ProfileId $erp.Id, $prod.Id -Confirm:$false

            $layers = Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -DefinitionId $definition.Id
            $layers.Profiles.Origin | Should -Be @('Environment Prod', 'Application ERP')
            $layers.Profiles[1].Settings['maxDop'] | Should -Be 4

            # Moving a layer changes which profile wins.
            $null = Set-SqlWizardProfileLayer -Context $Data.Admin -Id $application.Id -Move Up -Confirm:$false
            (Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -DefinitionId $definition.Id).Profiles.Origin | Should -Be @('Application ERP', 'Environment Prod')
        }
    }
}
